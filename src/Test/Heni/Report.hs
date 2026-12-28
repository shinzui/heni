-- | Versioned portable reports and read-only journal recovery.
module Test.Heni.Report
  ( StoredReport (..),
    ReportError (..),
    reportJSON,
    readReport,
    recoverReport,
    writeReport,
    appendJournal,
    runResultJSON,
  )
where

import Control.Exception
import Control.Monad (forM_, unless)
import Data.Aeson
import Data.Aeson.Key qualified as Key
import Data.Aeson.KeyMap qualified as KM
import Data.Aeson.Types (Parser, parseEither)
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as LBS
import Data.Foldable (toList)
import Data.List (find)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as Text
import System.Directory qualified as Dir
import System.FilePath (takeDirectory, (</>))
import System.IO
import Test.Heni.Case (CaseDefinition (..), mkRelativeTarget, mkSelectedCases)
import Test.Heni.Command (ProcessOutcome (..), Stage (..))
import Test.Heni.Expectation (StageEvidence (..))
import Test.Heni.Internal.Baseline (baselineSelection, needsTest)
import Test.Heni.Internal.Codec
import Test.Heni.Internal.Files (WorkspaceError, checkedPath)
import Test.Heni.Result
import Prelude hiding (sequence)

-- | Version-one run-result payload used by nonterminal renderers.
runResultJSON :: RunResult -> Value
runResultJSON = resultJSON

-- | Effective, redacted configuration and the authoritative classified result.
data StoredReport = StoredReport {metadata :: !Value, result :: !RunResult}
  deriving stock (Eq, Show)

-- | IO, schema, ledger, journal and evidence-containment failures.
newtype ReportError = ReportError Text
  deriving stock (Eq, Show)
  deriving anyclass (Exception)

-- | Stable v1 envelope, with codecs independent of Haskell constructor names.
reportJSON :: StoredReport -> Value
reportJSON StoredReport {metadata, result} =
  object
    ["schemaVersion" .= (1 :: Int), "toolVersion" .= String "0.1.0.0", "metadata" .= metadata, "result" .= resultJSON result]

parseReport :: Value -> Parser StoredReport
parseReport = strictObject "report" ["schemaVersion", "toolVersion", "metadata", "result"] $ \o -> do
  version <- o .: "schemaVersion"
  unless (version == (1 :: Int)) (fail "unsupported report schemaVersion")
  (_ :: Text) <- o .: "toolVersion"
  StoredReport <$> o .: "metadata" <*> (o .: "result" >>= parseResult)

-- | Atomic replacement within an exclusively allocated run directory. This
-- protects readers from half-written JSON, not from arbitrary storage failure.
writeReport :: FilePath -> StoredReport -> IO ()
writeReport directory stored = mask $ \restore -> do
  (temporary, file) <- openBinaryTempFile directory ".report-"
  let remove = do
        _ <- try (hClose file) :: IO (Either IOException ())
        exists <- Dir.doesFileExist temporary
        if exists then Dir.removeFile temporary else pure ()
  (restore (LBS.hPut file (encode (reportJSON stored))) >> hClose file >> Dir.renameFile temporary (directory </> "report.json")) `onException` remove

-- | Append a complete ledger snapshot after each observation. Sequence numbers
-- make missing, duplicate and reordered records detectable during recovery.
appendJournal :: FilePath -> Int -> Text -> StoredReport -> IO ()
appendJournal directory sequence event stored =
  withBinaryFile (directory </> "journal.jsonl") AppendMode $ \file -> do
    LBS.hPut file (encode (object ["sequence" .= sequence, "event" .= event, "report" .= reportJSON stored]))
    BS.hPut file "\n"
    hFlush file

-- | Read and validate summary accounting and every referenced log's containment
-- and existence. Nothing executes while reading evidence.
readReport :: FilePath -> IO (Either ReportError StoredReport)
readReport path = handleErrors $ do
  bytes <- BS.readFile path
  value <- either (throwIO . ReportError . Text.pack) pure (decodeJSON bytes)
  stored <- either (throwIO . ReportError . Text.pack) pure (parseEither parseReport value)
  validateArtifacts (takeDirectory path) stored
  pure stored

validateArtifacts :: FilePath -> StoredReport -> IO ()
validateArtifacts root StoredReport {metadata, result = RunResult {results}} = do
  case metadata of
    Object o | Just (Object cases) <- KM.lookup "caseDetails" o -> validateReuse o cases
    _ -> pure ()
  let caseStages = concat [stages | CaseResult {evidence = CaseEvidence {stages}} <- results]
      metadataStages = case metadata of
        Object o -> case KM.lookup "caseDetails" o of
          Just (Object cases) -> [value | Object details <- KM.elems cases, Object observation <- KM.elems details, Just value <- [KM.lookup "stage" observation]]
          _ -> []
        _ -> []
      resourceStages = case metadata of
        Object o -> case KM.lookup "resources" o of
          Just (Array events) -> [stage | Object event <- toList events, Just stage <- [KM.lookup "stage" event]]
          _ -> []
        _ -> []
  additionalStages <- mapM (either (throwIO . ReportError . Text.pack) pure . parseEither parseStage) (metadataStages ++ resourceStages)
  forM_ (caseStages ++ additionalStages) $ \StageEvidence {logPaths} -> forM_ logPaths $ \relative -> do
    target <- either (throwIO . ReportError . Text.pack . show) pure (mkRelativeTarget relative)
    path <- checkedPath root target
    exists <- Dir.doesFileExist path
    unless exists (throwIO (ReportError ("missing evidence artifact: " <> Text.pack relative)))

data BuildLineage = BuildLineage !Int !Int !Text
  deriving stock (Eq, Show)

data BuildObservation = BuildObservation !BuildLineage !Int !Text !(Maybe (Key, Text, BuildLineage, Int)) !Bool

validateReuse :: Object -> Object -> IO ()
validateReuse metadata cases = do
  observations <-
    mapM
      parseObservation
      [ ((cid, role), value)
      | (cid, Object fields) <- KM.toList cases,
        role <- ["baseline", "candidate"],
        Just value <- [KM.lookup (Key.fromText (role <> "-build-reuse")) fields]
      ]
  let byRole = Map.fromList observations
      bySequence = Map.fromList [((worker, serial), mode) | (_, BuildObservation (BuildLineage worker _ _) serial mode _ _) <- observations]
      buildsBySequence = Map.filter (/= "verified-skip") bySequence
  unless (Map.size bySequence == length observations) (invalid "duplicate worker build sequence")
  forM_ observations $ \((cid, role), BuildObservation lineage@(BuildLineage worker _ _) serial mode owner success) -> case owner of
    Nothing -> do
      unless (mode `elem` ["cold", "incremental"]) (invalid "verified skip has no owner")
      if success then requireStage cid (role <> "-build") Build >> pure () else pure ()
    Just (who, builtRole, ownerLineage, ownerSerial) -> do
      unless
        ( mode == "verified-skip"
            && role == "baseline"
            && success
            && detailsField cid "baseline-build" == Nothing
            && ownerLineage == lineage
            && ownerSerial < serial
            && (who, builtRole) /= (cid, role)
        )
        (invalid "invalid verified skip lineage")
      case Map.lookup (who, builtRole) byRole of
        Just (BuildObservation observed actualSerial builtMode Nothing True)
          | observed == lineage && actualSerial == ownerSerial && builtMode /= "verified-skip" -> do
              _ <- requireStage who (builtRole <> "-build") Build
              let latest = Map.lookupLT (worker, serial) buildsBySequence
              unless (fmap fst latest == Just (worker, ownerSerial)) (invalid "verified build owner was superseded")
          | otherwise -> invalid "verified build owner does not match the build observation"
        _ -> invalid "verified skip owner has no successful original build"
  forM_ (KM.toList cases) $ \(cid, _) -> case detailsField cid "baseline-reuse" of
    Just (Object reused) | KM.lookup "reused" reused == Just (Bool True) -> do
      owner <- case KM.lookup "ownerCase" reused of
        Just (String name) -> pure (Key.fromText name)
        _ -> invalid "reused baseline has no owner"
      unless (owner /= cid) (invalid "reused baseline points to itself")
      case detailsField owner "baseline-reuse" of
        Just (Object info) | KM.lookup "reused" info == Just (Bool True) -> invalid "reused baseline points to another cached result"
        _ -> pure ()
      let ownerBuild = Map.lookup (owner, "baseline") byRole
      case ownerBuild of
        Just (BuildObservation _ _ "verified-skip" (Just _) True) -> pure ()
        Just (BuildObservation _ _ _ Nothing True) -> requireStage owner "baseline-build" Build >> pure ()
        Just _ -> invalid "baseline owner has no verified successful build"
        Nothing -> requireLegacyBaseline owner
      def <- definitionFor owner
      case (ownerBuild, def) of
        (Just _, Nothing) -> invalid "Cabal baseline owner has no case definition"
        _ -> pure ()
      forM_ def $ \definition@CaseDefinition {expectation, test} ->
        if needsTest expectation && test /= Nothing
          then do
            observed <- requireStage owner "baseline-test" Test
            unless (baselineSelection definition observed) (invalid "baseline owner failed the required test selection")
          else pure ()
    _ -> pure ()
  where
    invalid = throwIO . ReportError
    parseValue parser = either (invalid . Text.pack) pure . parseEither parser
    detailsField cid field = do
      Object fields <- KM.lookup cid cases
      KM.lookup (Key.fromText field) fields
    requireLegacyBaseline cid = case detailsField cid "baseline-build" of
      Just (Object observed) | Just value <- KM.lookup "stage" observed -> do
        StageEvidence {outcome} <- parseValue parseStage value
        unless (outcome == Exited 0) (invalid "reused baseline owner did not build successfully")
      _ -> invalid "baseline owner has no original baseline"
    requireStage cid field expected = case detailsField cid field of
      Just (Object observation) | Just value <- KM.lookup "stage" observation -> do
        observed@StageEvidence {stage, outcome} <- parseValue parseStage value
        unless
          (stage == expected && outcome == Exited 0 && KM.lookup "errors" observation == Just (toJSON ([] :: [Text])) && validateStageEvidence observed == Right ())
          (invalid "build or baseline owner stage did not pass")
        pure observed
      _ -> invalid "build or baseline owner has no original stage"
    definitionFor cid = case KM.lookup "definitions" metadata of
      Just (Array definitions) -> case find hasId (toList definitions) of
        Just definition -> Just <$> parseValue parseCase definition
        Nothing -> pure Nothing
      _ -> pure Nothing
      where
        hasId (Object o) = KM.lookup "id" o == Just (String (Key.toText cid))
        hasId _ = False
    parseObservation (ref, value) =
      (ref,)
        <$> parseValue
          ( withObject "Cabal build observation" $ \o ->
              BuildObservation <$> parseLineage o <*> positive o "sequence" <*> o .: "mode" <*> (o .:? "owner" >>= traverse parseOwner) <*> o .: "successful"
          )
          value
    parseOwner = withObject "Cabal build owner" $ \o ->
      (,,,) <$> (Key.fromText <$> o .: "case") <*> o .: "role" <*> parseLineage o <*> positive o "sequence"
    parseLineage o = do
      identity <- o .: "inputIdentity"
      unless (Text.length identity == 64 && Text.all (`elem` ("0123456789abcdef" :: String)) identity) (fail "invalid Cabal input identity")
      BuildLineage <$> positive o "worker" <*> positive o "generation" <*> pure identity
    positive o key = do
      n <- o .: key
      unless (n > (0 :: Int)) (fail "invalid Cabal worker, generation or sequence")
      pure n

-- | Recover the last complete journal snapshot, ignoring only a truncated final
-- non-newline record. Interior corruption, sequence gaps and changed ledgers
-- are errors. The recovered run is explicitly untrustworthy and never resumed.
recoverReport :: FilePath -> IO (Either ReportError StoredReport)
recoverReport directory = handleErrors $ do
  bytes <- BS.readFile (directory </> "journal.jsonl")
  let lines' = BS.split 10 bytes
      complete = if BS.null bytes || BS.last bytes == 10 then init lines' else lines'
  records <- mapM decodeRecord (zip [0 :: Int ..] complete)
  usable <- case reverse records of
    [] -> throwIO (ReportError "empty journal")
    Right stored : _ -> pure stored
    Left why : rest | not (BS.null bytes) && BS.last bytes /= 10 && "end-of-input" `Text.isInfixOf` why -> case rest of
      Right stored : _ -> pure stored
      _ -> throwIO (ReportError "no complete journal record")
    Left why : _ -> throwIO (ReportError why)
  let interior = if not (BS.null bytes) && BS.last bytes /= 10 then init records else records
  forM_ interior (either (throwIO . ReportError) (const (pure ())))
  let ledgers = [ids | Right StoredReport {result = RunResult {selectedIds = ids}} <- records]
  case ledgers of
    first : rest -> unless (all (== first) rest) (throwIO (ReportError "journal selected ledger changed"))
    [] -> throwIO (ReportError "journal has no ledger")
  let StoredReport metadata RunResult {selectedIds, results, failures} = usable
  selected <- either (throwIO . ReportError . Text.pack . show) pure (mkSelectedCases selectedIds)
  recovered <- either (throwIO . ReportError . Text.pack . show) pure (summarizeRun selected results (failures ++ [RunInfrastructure "recovered journal; execution was not resumed"]))
  let stored = StoredReport metadata recovered
  validateArtifacts directory stored
  pure stored
  where
    decodeRecord (expected, line) = case decodeJSON line of
      Left why -> pure (Left (Text.pack why))
      Right value -> do
        record <-
          either
            (throwIO . ReportError . Text.pack)
            pure
            ( parseEither
                ( strictObject "journal record" ["sequence", "event", "report"] $ \o -> do
                    sequence <- o .: "sequence"
                    unless (sequence == expected) (fail "journal sequence gap or duplicate")
                    event <- o .: "event"
                    unless ((event :: Text) `elem` ["selected", "snapshot", "stage", "build-reuse", "resource", "resource-failure", "case", "finalized"]) (fail "unknown journal event")
                    o .: "report" >>= parseReport
                )
                value
            )
        pure (Right record)

handleErrors :: forall a. IO a -> IO (Either ReportError a)
handleErrors action =
  catches
    (Right <$> action)
    [ Handler (pure . Left :: ReportError -> IO (Either ReportError a)),
      Handler (\(e :: WorkspaceError) -> pure (Left (ReportError (Text.pack (show e))))),
      Handler (\(e :: IOException) -> pure (Left (ReportError (Text.pack (show e)))))
    ]
