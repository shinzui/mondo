module Main (main) where

import Control.Monad (forM, unless)
import Data.Foldable (toList)
import Data.List (isPrefixOf, nub)
import Distribution.PackageDescription
import Distribution.Pretty (prettyShow)
import Distribution.Simple.PackageDescription (readGenericPackageDescription)
import Distribution.Types.LibraryName (LibraryName (..))
import Distribution.Utils.Path (makeSymbolicPath)
import Distribution.Verbosity (silent)
import System.Environment (getArgs)
import System.Exit (exitFailure)

data Component = LibraryComponent | Program | Test | BenchmarkComponent | Setup
  deriving (Eq)

main :: IO ()
main = do
  args <- getArgs
  case args of
    ["--resolved"] -> do
      names <- nub . lines <$> getContents
      let forbidden = filter isKikan names
      if null forbidden
        then putStrLn "OK resolved production dependencies"
        else do
          mapM_ (putStrLn . ("VIOLATION resolved production dependency: " <>)) forbidden
          exitFailure
    files -> do
      checks <- forM files checkPackage
      unless (and checks) exitFailure

checkPackage :: FilePath -> IO Bool
checkPackage file = do
  description <- readGenericPackageDescription silent Nothing (makeSymbolicPath file)
  let owner = prettyShow (pkgName (package (packageDescription description)))
      violations =
        nub
          [ label <> " declares " <> prettyShow dependency <> " (" <> reason <> ")"
          | (component, label, dependencies) <- components description,
            dependency <- dependencies,
            Just reason <- [violation owner component dependency]
          ]
  if null violations
    then putStrLn ("OK " <> file)
    else mapM_ (putStrLn . (("VIOLATION " <> file <> ": ") <>)) violations
  pure (null violations)

-- Cabal expands common stanzas during parsing. Fold over every conditional
-- branch so flags or platform-specific dependencies cannot bypass the gate.
components :: GenericPackageDescription -> [(Component, String, [Dependency])]
components description =
  [ (LibraryComponent, "library", collect libBuildInfo tree)
  | tree <- toList (condLibrary description)
  ]
    <> [ (LibraryComponent, "library " <> prettyShow name, collect libBuildInfo tree)
       | (name, tree) <- condSubLibraries description
       ]
    <> [ (LibraryComponent, "foreign-library " <> prettyShow name, collect foreignLibBuildInfo tree)
       | (name, tree) <- condForeignLibs description
       ]
    <> [ (Program, "executable " <> prettyShow name, collect buildInfo tree)
       | (name, tree) <- condExecutables description
       ]
    <> [ (Test, "test-suite " <> prettyShow name, collect testBuildInfo tree)
       | (name, tree) <- condTestSuites description
       ]
    <> [ (BenchmarkComponent, "benchmark " <> prettyShow name, collect benchmarkBuildInfo tree)
       | (name, tree) <- condBenchmarks description
       ]
    <> [(Setup, "custom-setup", setupDepends info) | info <- toList (setupBuildInfo (packageDescription description))]
  where
    collect :: (Foldable t) => (a -> BuildInfo) -> t a -> [Dependency]
    collect getBuildInfo = foldMap (targetBuildDepends . getBuildInfo)

violation :: String -> Component -> Dependency -> Maybe String
violation owner component dependency
  | isKikan name = Just "Kikan service or binding"
  | owner == "mondo-api" && name `elem` ["warp", "servant-server"] = Just "HTTP server dependency in API"
  | name == "mondo-migrations" && testSupport `elem` libraries && not testSupportOnly =
      Just "migrations:test-support is available only to tests"
  | name == owner || not ("mondo-" `isPrefixOf` name) = Nothing
  | testSupportOnly = Nothing
  | component == Program
      && owner `elem` ["mondo-server", "mondo-workers"]
      && name == "mondo-migrations"
      && libraries == [LMainLibName] =
      Nothing
  | name `elem` allowedSiblings owner = Nothing
  | otherwise = Just "sibling dependency outside the package graph"
  where
    name = prettyShow (depPkgName dependency)
    libraries = toList (depLibraries dependency)
    testSupport = LSubLibName (mkUnqualComponentName "test-support")
    testSupportOnly = component == Test && name == "mondo-migrations" && libraries == [testSupport]

allowedSiblings :: String -> [String]
allowedSiblings owner = case owner of
  "mondo-api" -> ["mondo-core"]
  "mondo-server" -> ["mondo-api", "mondo-core"]
  "mondo-workers" -> ["mondo-core"]
  "mondo-client" -> ["mondo-api"]
  _ -> []

isKikan :: String -> Bool
isKikan name = any (\service -> name == service || (service <> "-") `isPrefixOf` name) services
  where
    services =
      [ "danwa",
        "en",
        "hiroba",
        "jinmyaku",
        "kanmon",
        "kansoku",
        "kawa",
        "keiei",
        "kikan",
        "kizashi",
        "madoguchi",
        "meibo",
        "nagare",
        "rei",
        "shikigami",
        "shomei"
      ]
