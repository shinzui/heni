-- Cabal's file monitor compares modification times at 100 ns precision.
module Test.Heni.Internal.BuildTime
  ( readBuildTick,
    prepareBuildTimes,
    advanceBuildTimes,
  )
where

import Control.Concurrent (threadDelay)
import Control.Exception (throwIO, tryJust)
import Control.Monad (forM_, unless)
import Data.Map.Strict qualified as Map
import Data.Time.Clock.POSIX (getPOSIXTime)
import Data.Word (Word64)
import GHC.Clock (getMonotonicTimeNSec)
import System.IO.Error (isDoesNotExistError)
import System.Posix.Files qualified as Posix

readBuildTick :: FilePath -> IO (Maybe Integer)
readBuildTick path = do
  observed <- tryJust (\e -> if isDoesNotExistError e then Just () else Nothing) (Posix.getSymbolicLinkStatus path)
  case observed of
    Left () -> pure Nothing
    Right st -> do
      unless (Posix.isDirectory st || (Posix.isRegularFile st && Posix.linkCount st == 1)) (throwIO (userError "unsafe build timestamp path"))
      pure (Just (ceiling (Posix.modificationTimeHiRes st * 10000000)))

-- Retouch with the current clock and confirm the filesystem stored a later tick.
prepareBuildTimes :: Map.Map FilePath Integer -> IO Word64
prepareBuildTimes = advanceBuildTimes 2000000000 readBuildTick touch
  where
    touch path = do
      st <- Posix.getSymbolicLinkStatus path
      now <- getPOSIXTime
      Posix.setFileTimesHiRes path (Posix.accessTimeHiRes st) now

advanceBuildTimes :: Word64 -> (FilePath -> IO (Maybe Integer)) -> (FilePath -> IO ()) -> Map.Map FilePath Integer -> IO Word64
advanceBuildTimes budget readTick touch previous = do
  started <- getMonotonicTimeNSec
  pending <- collisions previous
  if Map.null pending
    then pure 0
    else do
      wait started pending
      (\now -> (now - started) `div` 1000) <$> getMonotonicTimeNSec
  where
    collisions = Map.traverseMaybeWithKey $ \path old -> do
      observed <- readTick path
      pure (old <$ (observed >>= \tick -> if tick <= old then Just tick else Nothing))
    wait started pending = do
      withinDeadline started
      threadDelay 1000
      withinDeadline started
      forM_ (Map.keys pending) touch
      remaining <- collisions pending
      withinDeadline started
      unless (Map.null remaining) (wait started remaining)
    withinDeadline started = do
      now <- getMonotonicTimeNSec
      unless (now - started < budget) (throwIO (userError "build input timestamps did not advance before the deadline"))
