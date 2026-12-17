-- | What the rate limiter counts a request by. The key exists only in the
-- public process's memory: it is never logged, stored or exported.
module Mondo.Public.ClientKey
  ( ClientKey (..),
    TrustedProxies,
    noTrustedProxies,
    parseTrustedProxies,
    clientKey,
    networkOf,
  )
where

import Data.Bits (shiftL, (.&.), (.|.))
import Data.ByteString.Char8 qualified as Char8
import Data.IP (IP (..), IPRange (..), IPv4, IPv6, fromIPv4w, fromIPv6w, fromSockAddr, ipv4ToIPv6, isMatchedTo, toIPv4w)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Word (Word32, Word64)
import Network.HTTP.Types (RequestHeaders)
import Network.Socket (SockAddr)
import Text.Read (readMaybe)

-- | An IPv4 address, or the first 64 bits of an IPv6 address, so that one
-- client cannot take a fresh bucket for every address in its network. A
-- peer with no IP address, such as a Unix socket, is one key, and so is
-- every client a trusted proxy forwarded under a hop it could not name.
--
-- 'NetworkV6' is the /48 an IPv6 client belongs to, one end site, which has
-- its own wider bucket so that one site's many /64s cannot each take a
-- client's allowance.
data ClientKey = ClientV4 !Word32 | ClientV6 !Word64 | NetworkV6 !Word64 | ClientUnknown | ClientLocal
  deriving stock (Eq, Ord, Show)

-- | The network a client's key also counts against, when it has one.
networkOf :: ClientKey -> Maybe ClientKey
networkOf = \case
  ClientV6 prefix -> Just (NetworkV6 (prefix .&. 0xFFFFFFFFFFFF0000))
  _ -> Nothing

-- | Networks whose @X-Forwarded-For@ is believed. Empty by default.
newtype TrustedProxies = TrustedProxies [IPRange]
  deriving stock (Eq, Show)

noTrustedProxies :: TrustedProxies
noTrustedProxies = TrustedProxies []

-- | A comma-separated list of networks. A bare address is one host.
parseTrustedProxies :: Text -> Either Text TrustedProxies
parseTrustedProxies raw =
  TrustedProxies <$> traverse network (filter (not . Text.null) (map Text.strip (Text.splitOn "," raw)))
  where
    network value =
      let cidr
            | Text.any (== '/') value = value
            | Text.any (== ':') value = value <> "/128"
            | otherwise = value <> "/32"
       in maybe (Left ("Not an IP network: " <> value)) Right (readMaybe (Text.unpack cidr))

-- | The key for a request. When the socket peer is not a trusted proxy, the
-- key is the peer. When it is, @X-Forwarded-For@ is read from the right:
-- trusted proxies are passed over, and the first other hop is the client.
-- Nothing to its left is read, since the client wrote it. A hop that does
-- not parse keys 'ClientUnknown', never the proxy. A header that is absent
-- or names only trusted proxies leaves the peer. @Forwarded@ and
-- @X-Real-IP@ are ignored.
clientKey :: TrustedProxies -> SockAddr -> RequestHeaders -> ClientKey
clientKey proxies socket headers = case fst <$> fromSockAddr socket of
  Nothing -> ClientLocal
  Just peer
    | trusted proxies peer -> forwarded peer (reverse hops)
    | otherwise -> keyOf peer
  where
    hops =
      filter (not . Char8.null) . map Char8.strip $
        concatMap (Char8.split ',') [value | (name, value) <- headers, name == "X-Forwarded-For"]
    forwarded peer = \case
      [] -> keyOf peer
      hop : rest -> case parseHop hop of
        Just address
          | trusted proxies address -> forwarded peer rest
          | otherwise -> keyOf address
        Nothing -> ClientUnknown

trusted :: TrustedProxies -> IP -> Bool
trusted (TrustedProxies ranges) address = any (matches (canonical address)) ranges
  where
    matches (IPv4 value) (IPv4Range range) = value `isMatchedTo` range
    matches (IPv4 value) (IPv6Range range) = ipv4ToIPv6 value `isMatchedTo` range
    matches (IPv6 value) (IPv6Range range) = value `isMatchedTo` range
    matches (IPv6 _) (IPv4Range _) = False

-- | A bare address, IPv4 with a port, or bracketed IPv6 with an optional port.
parseHop :: Char8.ByteString -> Maybe IP
parseHop raw = readMaybe (Char8.unpack address)
  where
    value = Char8.strip raw
    address
      | Just rest <- Char8.stripPrefix "[" value = Char8.takeWhile (/= ']') rest
      | Char8.count ':' value == 1 = Char8.takeWhile (/= ':') value
      | otherwise = value

keyOf :: IP -> ClientKey
keyOf address = case canonical address of
  IPv4 value -> ClientV4 (fromIPv4w value)
  IPv6 value -> let (high, low, _, _) = fromIPv6w value in ClientV6 ((fromIntegral high `shiftL` 32) .|. fromIntegral low)

-- | An IPv4-mapped IPv6 address is its IPv4 address.
canonical :: IP -> IP
canonical = \case
  IPv6 value | Just mapped <- unmapped value -> IPv4 mapped
  other -> other
  where
    unmapped :: IPv6 -> Maybe IPv4
    unmapped value = case fromIPv6w value of
      (0, 0, 0xffff, low) -> Just (toIPv4w low)
      _ -> Nothing
