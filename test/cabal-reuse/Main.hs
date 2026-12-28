{-# LANGUAGE PackageImports #-}

module Main (main) where

import Control.Exception (IOException, bracket, try)
import Control.Monad (forM_, unless)
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Text qualified as Text
import Data.Word (Word64)
import System.Directory qualified as Dir
import System.FilePath ((</>))
import System.Posix.Files qualified as Posix
import System.Posix.Temp (mkdtemp)
import System.Timeout (timeout)
import Test.Heni.Internal.BuildTime
import "heni" Test.Heni
import "heni" Test.Heni.Process
import "heni" Test.Heni.Workspace

main :: IO ()
main = timeout 120000000 checks >>= maybe (error "native Cabal reuse watchdog expired") pure

checks :: IO ()
checks = bracket (Dir.getTemporaryDirectory >>= \p -> mkdtemp (p </> "heni-native-cabal-")) Dir.removePathForcibly $ \root -> do
  let config = root </> "cabal.config"
      cabalHome = root </> "cabal-home"
  Dir.createDirectory cabalHome
  writeFile config "-- Base-only fixture. No remote repositories are needed.\n"
  stuck <- try (advanceBuildTimes 5000000 (const (pure (Just 1))) (const (pure ())) (Map.singleton "unchanging" 1)) :: IO (Either IOException Word64)
  case stuck of
    Left _ -> pure ()
    Right _ -> error "accepted a clock that could not advance"
  forM_ (zip [(1 :: Int) ..] [["OK", "AA", "OK", "BB"], ["OK", "BB", "OK", "AA"]]) $ \(number, values) -> do
    let source = root </> show number
    Dir.createDirectory source
    writeFile (source </> "cabal.project") "packages: .\nwrite-ghc-environment-files: never\nactive-repositories: :none\n"
    writeFile (source </> "clock-fixture.cabal") (unlines ["cabal-version: 3.0", "name: clock-fixture", "version: 0.1.0.0", "executable clock-fixture", "  main-is: Main.hs", "  other-modules: Subject", "  build-depends: base", "  default-language: Haskell2010"])
    writeFile (source </> "Main.hs") "import Subject\nmain :: IO ()\nmain = putStrLn subject\n"
    writeSubject (source </> "Subject.hs") "OK"
    withSnapshot source defaultSnapshotPolicy $ \snapshot -> withWorkspace snapshot $ \workspace -> do
      let file = workspaceRoot workspace </> "Subject.hs"
          invoke step label stage exe args = do
            let command = Command exe args Set.empty Nothing [("CABAL_CONFIG", config), ("CABAL_DIR", cabalHome)] (either (error . show) id (mkStageBudget 30000000)) (OutputPolicy 65536)
                prefix = show number ++ "-" ++ show step ++ "-" ++ label
            ProcessReport {evidence = StageEvidence {outcome, transcript}, errors} <- runCommand (defaultProcessOptions root prefix) workspace stage command
            unless (outcome == Exited 0 && null errors) (error (show (label, outcome, transcript, errors)))
            Text.unpack . Text.strip . Text.pack <$> readFile (root </> prefix ++ ".stdout.log")
      forM_ (zip [(0 :: Int) ..] values) $ \(step, value) -> do
        if step == 0
          then pure ()
          else do
            st <- Posix.getFileStatus file
            Just previous <- readBuildTick file
            writeSubject file value
            Posix.setFileTimesHiRes file (Posix.accessTimeHiRes st) (Posix.modificationTimeHiRes st)
            collision <- readBuildTick file
            unless (collision == Just previous) (error "fixture did not establish an equal timestamp")
            _ <- prepareBuildTimes (Map.singleton file previous)
            advanced <- readBuildTick file
            unless (advanced > Just previous) (error "preparation did not advance the actual timestamp")
        _ <- invoke step "build" Build "cabal" ["build", "exe:clock-fixture", "--offline", "-j1"]
        binary <- invoke step "list-bin" Setup "cabal" ["list-bin", "exe:clock-fixture"]
        observed <- invoke step "execute" Test binary []
        unless (observed == value) (error ("compiled value mismatch: " ++ show (value, observed)))
  putStrLn "Real Cabal builds observed both equal-time edit orders and refused a stalled clock"
  where
    writeSubject file value = writeFile file ("module Subject where\nsubject :: String\nsubject = " ++ show (value :: String) ++ "\n")
