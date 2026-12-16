module Mondo.Api.Auth (Authenticated) where

import Servant.API (AuthProtect)

type Authenticated = AuthProtect "mondo-token"
