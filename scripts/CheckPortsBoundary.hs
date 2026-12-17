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

-- | A component of a package: its kind and its name, which is 'Nothing' for
-- the main library and the setup.
data ComponentId = ComponentId Component (Maybe String)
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
components :: GenericPackageDescription -> [(ComponentId, String, [Dependency])]
components description =
  [ (ComponentId LibraryComponent Nothing, "library", collect libBuildInfo tree)
  | tree <- toList (condLibrary description)
  ]
    <> [ (named LibraryComponent name, "library " <> prettyShow name, collect libBuildInfo tree)
       | (name, tree) <- condSubLibraries description
       ]
    <> [ (named LibraryComponent name, "foreign-library " <> prettyShow name, collect foreignLibBuildInfo tree)
       | (name, tree) <- condForeignLibs description
       ]
    <> [ (named Program name, "executable " <> prettyShow name, collect buildInfo tree)
       | (name, tree) <- condExecutables description
       ]
    <> [ (named Test name, "test-suite " <> prettyShow name, collect testBuildInfo tree)
       | (name, tree) <- condTestSuites description
       ]
    <> [ (named BenchmarkComponent name, "benchmark " <> prettyShow name, collect benchmarkBuildInfo tree)
       | (name, tree) <- condBenchmarks description
       ]
    <> [(ComponentId Setup Nothing, "custom-setup", setupDepends info) | info <- toList (setupBuildInfo (packageDescription description))]
  where
    collect :: (Foldable t) => (a -> BuildInfo) -> t a -> [Dependency]
    collect getBuildInfo = foldMap (targetBuildDepends . getBuildInfo)
    named kind name = ComponentId kind (Just (prettyShow name))

violation :: String -> ComponentId -> Dependency -> Maybe String
violation owner identity@(ComponentId component _) dependency
  | isKikan name = Just "Kikan service or binding"
  | Just allowed <- internalEdges owner identity,
    name == owner,
    any (`notElem` allowed) libraries =
      Just "same-package library outside the allowed internal edges"
  | isolated owner identity && name `elem` ["mondo-workers", "mondo-client"] =
      Just "public component depends on a process it must not reach"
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

-- | The public process's components: they reach the authenticated server,
-- the workers and the client through no dependency.
isolated :: String -> ComponentId -> Bool
isolated owner identity =
  owner == "mondo-server"
    && identity
      `elem` [ ComponentId LibraryComponent (Just "http-edge"),
               ComponentId LibraryComponent (Just "public-endpoint"),
               ComponentId Program (Just "mondo-public")
             ]

-- | The same-package libraries a component may use, where that is
-- restricted. The main library may use only the shared edge, and the public
-- components never the main library.
internalEdges :: String -> ComponentId -> Maybe [LibraryName]
internalEdges "mondo-server" identity = case identity of
  ComponentId LibraryComponent Nothing -> Just [internal "http-edge"]
  ComponentId LibraryComponent (Just "http-edge") -> Just []
  ComponentId LibraryComponent (Just "public-endpoint") -> Just [internal "http-edge"]
  ComponentId Program (Just "mondo-public") -> Just [internal "public-endpoint"]
  _ -> Nothing
  where
    internal = LSubLibName . mkUnqualComponentName
internalEdges _ _ = Nothing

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
