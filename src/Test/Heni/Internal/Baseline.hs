-- | Campaign-local single-flight baseline sharing. Keys may contain secrets and
-- are never serialized or hashed for portable reports.
module Test.Heni.Internal.Baseline (BaselineCache, newBaselineCache, clearBaselineCache, shareBaseline, needsTest, baselineSelection) where

import Control.Concurrent.MVar
import Control.Exception
import Data.Set qualified as Set
import Test.Heni.Case
import Test.Heni.Command
import Test.Heni.Expectation

newtype BaselineCache key value = BaselineCache (MVar [(key, MVar (Maybe value))])

newBaselineCache :: IO (BaselineCache key value)
newBaselineCache = BaselineCache <$> newMVar []

clearBaselineCache :: BaselineCache key value -> IO ()
clearBaselineCache (BaselineCache cache) = modifyMVar_ cache (const (pure []))

-- | The producer returns Nothing for an unshareable observation. Waiters then
-- execute independently. Cancellation publishes Nothing before rethrowing so
-- another worker can never remain blocked on abandoned ownership.
shareBaseline :: (Eq key) => BaselineCache key value -> key -> IO (Maybe value) -> IO (Bool, Maybe value)
shareBaseline (BaselineCache cache) key compute = mask $ \restore -> do
  (owner, slot) <- modifyMVar cache $ \entries -> case lookup key entries of
    Just existing -> pure (entries, (False, existing))
    Nothing -> do fresh <- newEmptyMVar; pure ((key, fresh) : entries, (True, fresh))
  if owner
    then do
      result <- try (restore compute)
      case result of
        Left (e :: SomeException) -> putMVar slot Nothing >> throwIO e
        Right value -> putMVar slot value >> pure (False, value)
    else do
      cached <- restore (readMVar slot)
      case cached of
        Just value -> pure (True, Just value)
        Nothing -> (False,) <$> restore compute

-- | Whether the expectation requires an actual baseline or candidate test.
needsTest :: Expectation -> Bool
needsTest BuildRejection {} = False
needsTest (Diagnostic Build _ _) = False
needsTest _ = True

-- | Confirm that a successful baseline test exercised the required selection.
baselineSelection :: CaseDefinition -> StageEvidence -> Bool
baselineSelection CaseDefinition {expectation = NamedTests expected _} StageEvidence {selection = SelectionEvidence {selected, executed, executedIds, failedIds, skippedIds}} =
  maybe False (> 0) selected && maybe False (> 0) executed && expected `Set.isSubsetOf` executedIds && Set.null failedIds && Set.null (expected `Set.intersection` skippedIds)
baselineSelection CaseDefinition {evidenceMode = StructuredTestsV1} StageEvidence {selection = SelectionEvidence {selected, executed, failedIds}} = maybe False (> 0) selected && maybe False (> 0) executed && Set.null failedIds
baselineSelection _ _ = True
