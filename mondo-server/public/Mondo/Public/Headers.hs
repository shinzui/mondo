-- | Headers on every response of the public process, errors included. A
-- handler that has found the form and checked the caller's origin grants
-- that origin through a per-request cell; only then does the response name
-- it, and never as a wildcard or with credentials.
module Mondo.Public.Headers
  ( CorsGrant (..),
    GrantKey,
    newGrantKey,
    grantOrigin,
    publicHeaders,
  )
where

import Data.IORef (IORef, newIORef, readIORef, writeIORef)
import Data.Text (Text)
import Data.Text.Encoding qualified as Text
import Data.Vault.Lazy qualified as Vault
import Network.HTTP.Types (HeaderName, hCacheControl, hSetCookie, hVary)
import Network.Wai (Middleware, mapResponseHeaders, vault)

-- | The origin a handler allows, and whether it answered a preflight.
data CorsGrant = CorsGrant
  { origin :: !Text,
    preflight :: !Bool
  }
  deriving stock (Eq, Show)

newtype GrantKey = GrantKey (Vault.Key (IORef (Maybe CorsGrant)))

newGrantKey :: IO GrantKey
newGrantKey = GrantKey <$> Vault.newKey

-- | Record the grant for the current request. Without the cell, which only
-- a request outside the middleware lacks, nothing is granted.
grantOrigin :: GrantKey -> Vault.Vault -> CorsGrant -> IO ()
grantOrigin (GrantKey key) cells grant = mapM_ (`writeIORef` Just grant) (Vault.lookup key cells)

publicHeaders :: GrantKey -> Middleware
publicHeaders (GrantKey key) app request reply = do
  cell <- newIORef Nothing
  app request {vault = Vault.insert key cell (vault request)} $ \response -> do
    grant <- readIORef cell
    reply (mapResponseHeaders (finish grant) response)
  where
    finish grant headers =
      fixed
        <> foldMap cors grant
        <> filter ((`notElem` replaced) . fst) headers
    fixed =
      [ (hCacheControl, "no-store"),
        ("X-Content-Type-Options", "nosniff"),
        ("Referrer-Policy", "no-referrer"),
        (hVary, "Origin")
      ]
    cors grant =
      (allowOrigin, Text.encodeUtf8 grant.origin)
        : if grant.preflight
          then
            [ ("Access-Control-Allow-Methods", "GET, POST"),
              ("Access-Control-Allow-Headers", "Content-Type, Idempotency-Key"),
              ("Access-Control-Max-Age", "600")
            ]
          else []
    replaced = hSetCookie : map fst fixed <> corsHeaders

allowOrigin :: HeaderName
allowOrigin = "Access-Control-Allow-Origin"

corsHeaders :: [HeaderName]
corsHeaders =
  [ allowOrigin,
    "Access-Control-Allow-Credentials",
    "Access-Control-Allow-Methods",
    "Access-Control-Allow-Headers",
    "Access-Control-Max-Age",
    "Access-Control-Expose-Headers"
  ]
