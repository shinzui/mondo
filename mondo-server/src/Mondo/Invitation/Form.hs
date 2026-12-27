{-# LANGUAGE PackageImports #-}
{-# LANGUAGE TemplateHaskell #-}

module Mondo.Invitation.Form (invitationForm, invitationFormHeaders) where

import Crypto.Hash (Digest, SHA256, hash)
import Data.ByteString (ByteString)
import Data.ByteString.Lazy qualified as Lazy
import Data.FileEmbed (embedStringFile)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding qualified as Text
import Mondo.Public.Api (HtmlPage (..))
import Network.HTTP.Types (ResponseHeaders)
import "ram" Data.ByteArray qualified as Ram
import "ram" Data.ByteArray.Encoding qualified as Ram

invitationForm :: HtmlPage
invitationForm =
  HtmlPage . Lazy.fromStrict . Text.encodeUtf8 $
    "<!doctype html><html lang=en><head><meta charset=utf-8>"
      <> "<meta name=viewport content=\"width=device-width, initial-scale=1\">"
      <> "<title>Invitation form</title><style>"
      <> style
      <> "</style></head><body><main id=form-content>"
      <> "<noscript><h1>JavaScript is required</h1><p>Enable JavaScript and reopen the link from your email to use this form.</p></noscript>"
      <> "</main><script>"
      <> script
      <> "</script></body></html>"

invitationFormHeaders :: ResponseHeaders
invitationFormHeaders =
  [ ("Referrer-Policy", "no-referrer"),
    ("X-Content-Type-Options", "nosniff"),
    ("Content-Security-Policy", Text.encodeUtf8 policy)
  ]
  where
    policy =
      Text.intercalate
        "; "
        [ "default-src 'none'",
          "script-src " <> hashSource script,
          "style-src " <> hashSource style,
          "connect-src 'self'",
          "frame-ancestors 'none'",
          "base-uri 'none'",
          "form-action 'none'"
        ]

hashSource :: Text -> Text
hashSource source =
  "'sha256-" <> Text.decodeUtf8 (Ram.convertToBase Ram.Base64 (Ram.convert (hash (Text.encodeUtf8 source) :: Digest SHA256) :: ByteString)) <> "'"

script :: Text
script = Text.pack $(embedStringFile "assets/invitation-form.js")

style :: Text
style =
  Text.unlines
    [ ":root{color-scheme:light dark;font:1rem/1.55 system-ui,sans-serif}",
      "body{margin:0;background:Canvas;color:CanvasText}",
      "main{max-width:38rem;margin:clamp(1rem,8vw,5rem) auto;padding:clamp(1rem,5vw,2rem);overflow-wrap:anywhere}",
      "h1{font-size:clamp(1.55rem,5vw,2.25rem);line-height:1.2;margin:0 0 1.25rem}",
      "h2{font-size:1.15rem}p{margin:.6rem 0 1rem;white-space:pre-wrap}",
      "fieldset{min-inline-size:0;border:0;padding:0;margin:0 0 1rem}",
      "label{display:block;padding:.35rem 0}label input{margin-right:.6rem}",
      "input:not([type=radio],[type=checkbox]),textarea{font:inherit;box-sizing:border-box;max-width:100%;padding:.45rem;width:100%}",
      "button{font:inherit;font-weight:600;padding:.5rem .9rem;margin:.4rem .5rem .4rem 0;min-height:2.75rem;cursor:pointer}",
      "button:disabled{cursor:wait}button[data-primary]{background:#15544a;color:#fff;border:2px solid #15544a;border-radius:.25rem}",
      "button:focus-visible,input:focus-visible,textarea:focus-visible{outline:3px solid #277cbe;outline-offset:3px}",
      "[role=alert]{font-weight:600}.review{padding-left:1.5rem}.review li{padding:.5rem 0;border-bottom:1px solid GrayText}",
      ".review p{margin:0}"
    ]
