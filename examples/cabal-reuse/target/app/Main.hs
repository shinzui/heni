module Main (main) where

import Helper (display)
import Subject (subject)
import System.Environment (getArgs)
import System.Exit (exitFailure)

main :: IO ()
main = do
  selector <- unwords <$> getArgs
  display (selector ++ " " ++ subject)
  if subject == "OK" then pure () else exitFailure
