-- | Headers on every response of the public process, errors included. A
-- handler that has found the form and checked the caller's origin grants
-- that origin through a per-request cell; only then does the response name
-- it, and never as a wildcard or with credentials. An HTML page grants its
-- content security policy through the same cell.
module Mondo.Public.Headers
  ( CorsGrant (..),
    PagePolicy (..),
    GrantKey,
    newGrantKey,
    grantOrigin,
    grantPage,
    publicHeaders,
  )
where

import Data.ByteString (ByteString)
import Data.IORef (IORef, modifyIORef', newIORef, readIORef)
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

-- | The headers of an HTML page. A page that holds the form sends its own
-- origin as the referrer of its post, so the post can pass the origin check
-- without the page's address reaching another origin.
data PagePolicy = PagePolicy
  { contentSecurity :: !ByteString,
    holdsForm :: !Bool,
    denyFraming :: !Bool
  }
  deriving stock (Eq, Show)

data Grants = Grants !(Maybe CorsGrant) !(Maybe PagePolicy)

newtype GrantKey = GrantKey (Vault.Key (IORef Grants))

newGrantKey :: IO GrantKey
newGrantKey = GrantKey <$> Vault.newKey

-- | Record the grant for the current request. Without the cell, which only
-- a request outside the middleware lacks, nothing is granted.
grantOrigin :: GrantKey -> Vault.Vault -> CorsGrant -> IO ()
grantOrigin (GrantKey key) cells grant = mapM_ (`modifyIORef'` \(Grants _ page) -> Grants (Just grant) page) (Vault.lookup key cells)

grantPage :: GrantKey -> Vault.Vault -> PagePolicy -> IO ()
grantPage (GrantKey key) cells policy = mapM_ (`modifyIORef'` \(Grants cors _) -> Grants cors (Just policy)) (Vault.lookup key cells)

publicHeaders :: GrantKey -> Middleware
publicHeaders (GrantKey key) app request reply = do
  cell <- newIORef (Grants Nothing Nothing)
  app request {vault = Vault.insert key cell (vault request)} $ \response -> do
    Grants grant page <- readIORef cell
    reply (mapResponseHeaders (finish grant page) response)
  where
    finish grant page headers =
      fixed page
        <> foldMap cors grant
        <> foldMap policy page
        <> filter ((`notElem` replaced) . fst) headers
    fixed :: Maybe PagePolicy -> [(HeaderName, ByteString)]
    fixed page =
      [ (hCacheControl, "no-store"),
        ("X-Content-Type-Options", "nosniff"),
        ("Referrer-Policy", if maybe False (.holdsForm) page then "same-origin" else "no-referrer"),
        (hVary, "Origin")
      ]
    policy page =
      ("Content-Security-Policy", page.contentSecurity)
        : [("X-Frame-Options", "DENY") | page.denyFraming]
    cors grant =
      (allowOrigin, Text.encodeUtf8 grant.origin)
        : if grant.preflight
          then
            [ ("Access-Control-Allow-Methods", "GET, POST"),
              ("Access-Control-Allow-Headers", "Content-Type, Idempotency-Key"),
              ("Access-Control-Max-Age", "600")
            ]
          else []
    replaced = hSetCookie : map fst (fixed Nothing) <> corsHeaders <> ["Content-Security-Policy", "X-Frame-Options"]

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
