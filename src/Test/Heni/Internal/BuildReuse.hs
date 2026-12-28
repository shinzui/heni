{-# OPTIONS_HADDOCK not-home #-}

-- | Implementation detail for worker transitions and verified Cabal receipts.
module Test.Heni.Internal.BuildReuse
  ( BuildReuse (..),
    BuildReuseError (..),
    BuildWorker,
    BuildOwner (..),
    CabalInputs (..),
    cabalContract,
    providerIdentity,
    validateBuildReuse,
    reservedEnvironment,
    validateCabalCommand,
    withBuildWorker,
    retireBuildWorker,
    withBuildCandidate,
    withBuildInputs,
    confirmBuild,
    withCabalInputs,
    publishCabalBuild,
    checkUnsuccessfulCabalBuild,
    verifyCabalBuild,
  )
where

import Control.Exception
import Control.Monad (forM, forM_, unless, when)
import Data.Aeson
import Data.Aeson.Types (parseMaybe)
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as LBS
import Data.Char (isAsciiLower, isAsciiUpper, isDigit)
import Data.IORef
import Data.List (stripPrefix)
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Word (Word64)
import System.Directory qualified as Dir
import System.FilePath (isAbsolute, splitDirectories, takeDirectory, takeFileName, (</>))
import System.IO (IOMode (ReadMode), withBinaryFile)
import System.IO.Error (isDoesNotExistError)
import System.Posix.Files qualified as Posix
import Test.Heni.Case
import Test.Heni.Command
import Test.Heni.Internal.BuildTime
import Test.Heni.Internal.Codec (decodeJSON, strictObject)
import Test.Heni.Internal.Files
import Test.Heni.Workspace

-- | A custom consumer supplies a content-aware verifier. The Cabal variant
-- delegates incremental correctness to the declared Cabal/GHC toolchain.
data BuildReuse
  = BuildReuse
      { contractIdentity :: !Text,
        retainedDirectories :: ![RelativeTarget],
        prepareInputs :: !(Workspace -> IO ()),
        verifyBuildObservation :: !(Workspace -> Text -> IO (Either Text ()))
      }
  | CabalBuildReuse !Text

-- | Invalid retained state or build observation. Cancellation propagates separately.
newtype BuildReuseError = BuildReuseError Text
  deriving stock (Eq, Show)
  deriving anyclass (Exception)

-- | One private worker workspace and its current build generation.
data BuildWorker key = BuildWorker !SourceSnapshot !BuildReuse !Workspace !(IORef (WorkerState key)) !(IORef Int)

data WorkerState key
  = Initial
  | Active !key !Inventory !(Map.Map FilePath Integer) !Int !(Maybe BuildSuccess)
  | Retired !Int

-- | The case, role and sequence of the actual build that supplied verified artifacts.
data BuildOwner = BuildOwner
  { ownerCase :: !Text,
    ownerRole :: !Text,
    ownerSequence :: !Int
  }
  deriving stock (Eq, Show)

data Receipt = Receipt !Text !Int !Text
  deriving stock (Eq, Show)

data BuildSuccess = BuildSuccess !BuildOwner !Receipt

-- | Prepared source inputs and verification data for one Cabal transition.
data CabalInputs = CabalInputs
  { cabalWorkspace :: !Workspace,
    cabalInventory :: !Inventory,
    cabalInputId :: !Text,
    cabalGeneration :: !Int,
    cabalSequence :: !Int,
    cabalInitialization :: !(Maybe Text),
    cabalReusedOwner :: !(Maybe BuildOwner),
    cabalChangedFiles :: !Int,
    cabalTimestampWait :: !Word64,
    cabalReceipt :: !Receipt
  }

-- | Versioned identity of the trusted Cabal provider contract.
cabalContract :: Text
cabalContract = "cabal-incremental/v1"

-- | Declared custom contract or versioned Cabal provider identity.
providerIdentity :: BuildReuse -> Text
providerIdentity BuildReuse {contractIdentity} = contractIdentity
providerIdentity CabalBuildReuse {} = cabalContract

retainedNames :: BuildReuse -> [FilePath]
retainedNames BuildReuse {retainedDirectories} = map targetPath retainedDirectories
retainedNames CabalBuildReuse {} = ["dist-newstyle", ".heni-build"]

-- | Require a nonblank contract and restrict retained roots to approved names.
validateBuildReuse :: BuildReuse -> Either ConfigError ()
validateBuildReuse provider = case provider of
  BuildReuse {contractIdentity} -> do
    unless (not (Text.null (Text.strip contractIdentity)) && not (null names)) (Left (ConfigError "buildReuse" "nonempty contract and build directories required"))
    unless (all (`elem` ["dist", "dist-newstyle", ".heni-build"]) names) (Left (ConfigError "buildReuse.directories" "only dist, dist-newstyle or .heni-build can be retained"))
  CabalBuildReuse toolchain ->
    when (Text.null (Text.strip toolchain)) (Left (ConfigError "buildReuse.toolchain" "declare a nonblank toolchain identity"))
  where
    names = retainedNames provider

-- | Runner-owned names removed from inherited stage environments.
reservedEnvironment :: [String]
reservedEnvironment = ["HENI_EVIDENCE_FILE", "HENI_RUN_ID", "HENI_CASE_ID", "HENI_STAGE", "HENI_ROLE", "HENI_ATTEMPT", "HENI_SELECTOR", "HENI_REPLAY_TOKEN", "HENI_REPLAY_GENERATOR", "HENI_BUILD_INPUT_ID"]

-- | Validate the direct, workspace-rooted Cabal component build contract.
validateCabalCommand :: Command -> Either ConfigError ()
validateCabalCommand Command {executable, arguments, workingDirectory, environment} = do
  unless (executable == "cabal" || (isAbsolute executable && takeFileName executable == "cabal")) (bad "use a direct cabal build command")
  unless (workingDirectory == Nothing) (bad "run cabal build from the workspace root")
  unless (all ((`notElem` reservedEnvironment) . fst) environment) (bad "remove runner-owned environment overrides from the build command")
  case arguments of
    "build" : args | any target args && all allowed args -> Right ()
    _ -> bad "use cabal build with explicit component targets and optional --offline, -jN or -O0/-O1/-O2"
  where
    bad = Left . ConfigError "buildReuse.command"
    allowed arg = target arg || arg `elem` ["--offline", "-O", "-O0", "-O1", "-O2"] || jobs arg
    jobs arg = case stripPrefix "-j" arg of
      Just digits -> not (null digits) && all isDigit digits && any (/= '0') digits
      Nothing -> False
    target arg = case Text.splitOn ":" (Text.pack arg) of
      [kind, name] -> component kind name
      [pkg, kind, name] -> validName pkg && component kind name
      _ -> False
    component kind name = kind `elem` ["exe", "lib", "test", "bench", "flib"] && validName name
    validName name = case Text.uncons name of
      Just (first, _) -> alphaNum first && Text.all (\c -> alphaNum c || c == '-' || c == '_') name
      Nothing -> False
    alphaNum c = isAsciiLower c || isAsciiUpper c || isDigit c

-- | Allocate an exclusive retained workspace scoped to the worker callback.
withBuildWorker :: SourceSnapshot -> BuildReuse -> (BuildWorker key -> IO a) -> IO a
withBuildWorker snapshot provider action = withWorkspace snapshot $ \workspace -> do
  state <- newIORef Initial
  serial <- newIORef 0
  action (BuildWorker snapshot provider workspace state serial)

-- | Discard reuse eligibility for the current generation.
retireBuildWorker :: BuildWorker key -> IO ()
retireBuildWorker (BuildWorker _ _ _ state _) = modifyIORef' state $ \case
  Initial -> Retired 0
  Active _ _ _ generation _ -> Retired generation
  retired -> retired

-- | Restore checked staged inputs for a custom build provider.
withBuildCandidate :: (Eq key) => BuildWorker key -> key -> Workspace -> (Workspace -> Text -> IO a) -> IO a
withBuildCandidate worker key staged action =
  (inventory (const False) (workspaceRoot staged) >>= \expected -> withBuildInputs worker key expected action)
    `onException` retireBuildWorker worker

-- | Restore an inventory already verified by candidate staging.
withBuildInputs :: (Eq key) => BuildWorker key -> key -> Inventory -> (Workspace -> Text -> IO a) -> IO a
withBuildInputs worker@(BuildWorker _ provider workspace _ _) key expected action = case provider of
  CabalBuildReuse {} -> throwIO (BuildReuseError "Cabal reuse requires runner-managed build verification")
  BuildReuse {prepareInputs} ->
    withTransition worker key expected False $ \_ _ _ _ _ -> do
      prepareInputs workspace
      verifyInputs provider workspace expected
      action workspace (inputIdentity expected)

-- | Ask the custom provider to verify a normal build exit against staged inputs.
confirmBuild :: BuildWorker key -> Text -> IO ()
confirmBuild (BuildWorker _ provider workspace _ _) inputId = case provider of
  CabalBuildReuse {} -> throwIO (BuildReuseError "Cabal reuse requires runner-managed build verification")
  BuildReuse {verifyBuildObservation} ->
    verifyBuildObservation workspace inputId >>= either (throwIO . BuildReuseError) pure

-- | Prepare one transition and check or clear the prior receipt before use.
withCabalInputs :: (Eq key) => BuildWorker key -> key -> Inventory -> Bool -> Text -> Int -> (CabalInputs -> IO a) -> IO a
withCabalInputs worker@(BuildWorker _ _ workspace _ serial) key expected allowSkip run workerNumber action =
  withTransition worker key expected allowSkip $ \generation initialization success changed waited -> do
    step <- atomicModifyIORef' serial (\n -> (n + 1, n + 1))
    let inputId = inputIdentity expected
        token = Text.intercalate "/" (run : map (Text.pack . show) [workerNumber, generation, step])
        (owner, receipt) = case success of
          Just (BuildSuccess previous verified) -> (Just previous, verified)
          Nothing -> (Nothing, Receipt inputId generation token)
        inputs = CabalInputs workspace expected inputId generation step initialization owner changed waited receipt
    case owner of
      Just _ -> verifyCabalBuild worker inputs
      Nothing -> do
        path <- receiptPath workspace
        existing <- receiptExists path
        when existing (Dir.removeFile path)
    action inputs

inputIdentity :: Inventory -> Text
inputIdentity = inventoryDigest "heni-build-input-v1"

-- State is installed before entering the callback. A retirement inside the
-- callback therefore cannot be overwritten by its normal return.
withTransition :: (Eq key) => BuildWorker key -> key -> Inventory -> Bool -> (Int -> Maybe Text -> Maybe BuildSuccess -> Int -> Word64 -> IO a) -> IO a
withTransition worker@(BuildWorker snapshot provider workspace state _) key expected allowSkip action =
  operation `onException` retireBuildWorker worker
  where
    root = workspaceRoot workspace
    operation = do
      when (any (excludedInput provider . targetPath) (Map.keys expected)) (throwIO (BuildReuseError "source input is under a retained build directory"))
      let pristine = snapshotFiles snapshot
          reset generation reason = do
            resetWorkspace snapshot workspace
            pure (pristine, Map.empty, generation + 1, Just reason, Nothing)
      (previous, ticks, generation, initialization, priorSuccess) <-
        readIORef state >>= \case
          Initial -> pure (pristine, Map.empty, 1, Just "initial", Nothing)
          Active old files times current success
            | old == key -> pure (files, times, current, Nothing, success)
            | otherwise -> verifyInputs provider workspace files >> reset current "configuration-changed"
          Retired current -> reset current "retired"
      verifyInputs provider workspace previous
      let changes = changedInputs previous expected
          success = if allowSkip && Set.null changes then priorSuccess else Nothing
          oldDirs = directories previous
          newDirs = directories expected
          entryChanges = Set.filter (\p -> fmap bytes (Map.lookup p previous) /= fmap bytes (Map.lookup p expected)) changes
          affected =
            Set.map targetPath changes
              <> Set.map (takeDirectory . targetPath) entryChanges
              <> Set.map takeDirectory (Set.delete "." ((oldDirs Set.\\ newDirs) <> (newDirs Set.\\ oldDirs)))
              <> (oldDirs Set.\\ newDirs)
              <> (newDirs Set.\\ oldDirs)
          paths files dirs = Set.map (root </>) (affected `Set.intersection` (Set.map targetPath (Map.keysSet files) <> dirs))
      before <- case provider of
        BuildReuse {} -> pure Map.empty
        CabalBuildReuse {} -> Map.unionWith max ticks <$> captureTicks (paths previous oldDirs)
      writeIORef state (Active key previous before generation success)
      restoreInputs root previous expected changes
      verifyInputs provider workspace expected
      (times, waited) <- case provider of
        BuildReuse {} -> pure (Map.empty, 0)
        CabalBuildReuse {} -> do
          let surviving = paths expected newDirs
          waited <- prepareBuildTimes (Map.restrictKeys before surviving)
          current <- captureTicks surviving
          pure (Map.unionWith max before current, waited)
      verifyInputs provider workspace expected
      writeIORef state (Active key expected times generation success)
      value <- action generation initialization success (Set.size changes) waited
      verifyInputs provider workspace expected
      pure value
    directories = Set.fromList . concatMap parentDirectories . Map.keys
    captureTicks paths = Map.fromList . catMaybes <$> forM (Set.toList paths) (\p -> fmap (p,) <$> readBuildTick p)

excludedInput :: BuildReuse -> FilePath -> Bool
excludedInput provider path = case splitDirectories path of
  first : _ -> first `elem` retainedNames provider
  [] -> False

verifyInputs :: BuildReuse -> Workspace -> Inventory -> IO ()
verifyInputs provider workspace expected = do
  let root = workspaceRoot workspace
  rootStatus <- Posix.getSymbolicLinkStatus root
  unless (Posix.isDirectory rootStatus) (throwIO (BuildReuseError "retained workspace root must be a real directory"))
  forM_ (retainedNames provider) $ \name ->
    tryIO (Posix.getSymbolicLinkStatus (root </> name)) >>= \case
      Left e | isDoesNotExistError e -> pure ()
      Left e -> throwIO e
      Right st -> unless (Posix.isDirectory st) (throwIO (BuildReuseError "retained root must be a real directory"))
  actual <- privateInventory (excludedInput provider) root
  unless (actual == expected) (throwIO (BuildReuseError "unexpected source/generated state in retained worker"))

receiptPath :: Workspace -> IO FilePath
receiptPath workspace = checkedWorkspacePath workspace receiptTarget
  where
    receiptTarget = either (error . show) id (mkRelativeTarget ".heni-build/receipt.json")

receiptExists :: FilePath -> IO Bool
receiptExists path =
  tryIO (Posix.getSymbolicLinkStatus path) >>= \case
    Left e | isDoesNotExistError e -> pure False
    Left e -> throwIO e
    Right st
      | Posix.isRegularFile st && Posix.linkCount st == 1 && Posix.fileSize st <= 4096 -> pure True
      | otherwise -> throwIO (BuildReuseError "Cabal build receipt is not a private regular file of the expected size")

-- | Publish and verify a receipt after a successful supervised build.
publishCabalBuild :: BuildWorker key -> CabalInputs -> BuildOwner -> IO ()
publishCabalBuild (BuildWorker _ provider workspace state _) CabalInputs {cabalInventory, cabalReceipt = receipt@(Receipt inputId generation token)} owner = do
  verifyInputs provider workspace cabalInventory
  path <- receiptPath workspace
  exists <- receiptExists path
  when exists (throwIO (BuildReuseError "build command created its own receipt"))
  Dir.createDirectoryIfMissing True (takeDirectory path)
  atomicFile path 0o600 (LBS.toStrict (encode (object ["version" .= (1 :: Int), "inputIdentity" .= inputId, "generation" .= generation, "invocation" .= token])))
  verifyReceipt workspace receipt
  modifyIORef' state $ \case
    Active key files times current _ -> Active key files times current (Just (BuildSuccess owner receipt))
    other -> other

-- | Check source integrity and receipt absence after an unsuccessful build.
checkUnsuccessfulCabalBuild :: BuildWorker key -> CabalInputs -> IO ()
checkUnsuccessfulCabalBuild (BuildWorker _ provider workspace _ _) CabalInputs {cabalInventory} = do
  verifyInputs provider workspace cabalInventory
  path <- receiptPath workspace
  exists <- receiptExists path
  when exists (throwIO (BuildReuseError "unsuccessful Cabal build left a receipt"))

-- | Check source and the exact current Cabal receipt before artifact use.
verifyCabalBuild :: BuildWorker key -> CabalInputs -> IO ()
verifyCabalBuild (BuildWorker _ provider workspace _ _) CabalInputs {cabalInventory, cabalInputId, cabalGeneration, cabalReceipt = receipt@(Receipt receiptInput receiptGeneration _)} = do
  unless (receiptInput == cabalInputId && receiptGeneration == cabalGeneration) (throwIO (BuildReuseError "Cabal receipt does not cover the current build inputs"))
  verifyInputs provider workspace cabalInventory
  verifyReceipt workspace receipt

verifyReceipt :: Workspace -> Receipt -> IO ()
verifyReceipt workspace cabalReceipt = do
  path <- receiptPath workspace
  exists <- receiptExists path
  unless exists (throwIO (BuildReuseError "missing Cabal build receipt"))
  content <- withBinaryFile path ReadMode (\h -> BS.hGet h 4097)
  let decodeReceipt = strictObject "Cabal receipt" ["version", "inputIdentity", "generation", "invocation"] $ \o -> do
        version <- o .: "version"
        unless (version == (1 :: Int)) (fail "unsupported receipt version")
        Receipt <$> o .: "inputIdentity" <*> o .: "generation" <*> o .: "invocation"
  unless ((either (const Nothing) (parseMaybe decodeReceipt) (decodeJSON content)) == Just cabalReceipt) $
    throwIO (BuildReuseError "stale or malformed Cabal build receipt")
