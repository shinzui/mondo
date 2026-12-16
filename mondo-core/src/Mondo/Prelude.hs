{-# LANGUAGE PackageImports #-}
{-# LANGUAGE NoImplicitPrelude #-}

-- | Shared vocabulary. Import Data.Generics.Labels locally where needed;
-- its orphan IsLabel instance must not leak into the Keiki DSL.
module Mondo.Prelude
  ( module Prelude,
    module Control.Lens,
  )
where

import Control.Lens
import "base" Prelude
