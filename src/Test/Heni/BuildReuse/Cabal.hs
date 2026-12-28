-- | Opt in to the trusted Cabal/GHC incremental build contract.
module Test.Heni.BuildReuse.Cabal (cabalBuildReuse) where

import Data.Text (Text)
import Test.Heni.BuildReuse (BuildReuse (..), validateBuildReuse)
import Test.Heni.Case (ConfigError)

-- | The label identifies the caller's stable toolchain and external inputs.
cabalBuildReuse :: Text -> Either ConfigError BuildReuse
cabalBuildReuse toolchain = CabalBuildReuse toolchain <$ validateBuildReuse (CabalBuildReuse toolchain)
