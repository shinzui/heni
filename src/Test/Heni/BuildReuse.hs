-- | Explicit build-tool contracts for retaining private worker artifacts.
module Test.Heni.BuildReuse
  ( BuildReuse (..),
    BuildWorker,
    BuildReuseError (..),
    validateBuildReuse,
    withBuildWorker,
    withBuildCandidate,
    confirmBuild,
    retireBuildWorker,
  )
where

import Test.Heni.Internal.BuildReuse
