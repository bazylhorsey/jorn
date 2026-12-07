module CommandTest exposing (suite)

import Cli.Command as Command exposing (Command(..))
import Expect
import Json.Encode as Encode
import Test exposing (Test, describe, test)


run : List String -> Maybe String -> Result String String
run args packageJson =
    Command.command args packageJson |> Result.map (Command.encode >> Encode.encode 0)


fails : String -> List String -> Maybe String -> String -> Test
fails what args packageJson start =
    test what <|
        \_ ->
            case run args packageJson of
                Err problem ->
                    Expect.equal True (String.startsWith start problem)
                        |> Expect.onFail problem

                Ok answer ->
                    Expect.fail ("ran: " ++ answer)


section : String -> Maybe String
section json =
    Just ("{ \"name\": \"site\", \"jorn\": " ++ json ++ " }")


suite : Test
suite =
    describe "The jorn command's arguments and settings"
        [ test "build takes the site and its flags" <|
            \_ ->
                run [ "build", "src/My.elm", "--out", "public", "--minify", "--elm=./elm" ] Nothing
                    |> Expect.equal (Ok "{\"build\":{\"site\":\"src/My.elm\",\"out\":\"public\",\"elm\":\"./elm\",\"minify\":true}}")
        , test "dev has a port, and the proxies in the order they were given" <|
            \_ ->
                run [ "dev", "--port", "0", "--proxy", "/api=http://localhost:3000/api", "--proxy=/v1=http://localhost:3000/v1" ] Nothing
                    |> Expect.equal (Ok "{\"dev\":{\"port\":0,\"proxy\":{\"/api\":\"http://localhost:3000/api\",\"/v1\":\"http://localhost:3000/v1\"}}}")
        , test "dev's port is 1234 unless it's set" <|
            \_ ->
                run [ "dev" ] Nothing
                    |> Expect.equal (Ok "{\"dev\":{\"port\":1234,\"proxy\":{}}}")
        , test "--help and -h show the usage" <|
            \_ ->
                Expect.equal [ Ok Help, Ok Help ] [ Command.command [ "--help" ] Nothing, Command.command [ "build", "-h" ] Nothing ]
        , test "everything after -- is a positional" <|
            \_ ->
                run [ "build", "--", "--odd.elm" ] Nothing
                    |> Expect.equal (Ok "{\"build\":{\"site\":\"--odd.elm\",\"minify\":false}}")
        , fails "no command is the usage" [] Nothing "Usage: jorn build"
        , fails "a command jorn doesn't have is the usage" [ "serve" ] Nothing "Usage: jorn build"
        , fails "so is a second site" [ "build", "a.elm", "b.elm" ] Nothing "Usage: jorn build"
        , fails "an option jorn doesn't know is a mistake" [ "build", "--fast" ] Nothing "Unknown option '--fast'."
        , fails "so is a short one" [ "build", "-x" ] Nothing "Unknown option '-x'."
        , fails "an option that needs a value needs one" [ "build", "--out" ] Nothing "Option '--out <value>' needs a value."
        , fails "and doesn't take the next option for it" [ "build", "--out", "--minify" ] Nothing "Option '--out <value>' needs a value, and --minify looks like an option."
        , fails "a switch takes no value" [ "build", "--minify=yes" ] Nothing "Option '--minify' takes no value."
        , fails "--host, --port and --proxy are for dev" [ "build", "--port", "80" ] Nothing "--host, --port and --proxy are for jorn dev."
        , fails "--minify is for build" [ "dev", "--minify" ] Nothing "--minify is for jorn build."
        , test "codecs takes types and --check" <|
            \_ ->
                run [ "codecs", "Main.Model", "Shared", "--check" ] Nothing
                    |> Expect.equal (Ok "{\"codecs\":{\"types\":[\"Main.Model\",\"Shared\"],\"check\":true}}")
        , test "codecs takes its types from package.json when it's given none" <|
            \_ ->
                run [ "codecs" ] (section "{ \"codecs\": [\"Main.Model\"] }")
                    |> Expect.equal (Ok "{\"codecs\":{\"types\":[\"Main.Model\"],\"check\":false}}")
        , test "and the types it's given win over them" <|
            \_ ->
                run [ "codecs", "Types" ] (section "{ \"codecs\": [\"Main.Model\"] }")
                    |> Expect.equal (Ok "{\"codecs\":{\"types\":[\"Types\"],\"check\":false}}")
        , test "build and dev write the codecs package.json lists" <|
            \_ ->
                run [ "build" ] (section "{ \"codecs\": [\"Main.Model\"] }")
                    |> Expect.equal (Ok "{\"build\":{\"codecs\":[\"Main.Model\"],\"minify\":false}}")
        , test "codecs keeps versions of the model package.json names" <|
            \_ ->
                run [ "codecs", "--new-version" ] (section "{ \"codecs\": [\"Shared\"], \"migrations\": \"Types.Model\" }")
                    |> Expect.equal (Ok "{\"codecs\":{\"types\":[\"Shared\"],\"check\":false,\"migrations\":\"Types.Model\",\"newVersion\":true}}")
        , test "or the one --migrations names" <|
            \_ ->
                run [ "codecs", "--migrations", "Main.Model" ] (section "{ \"migrations\": \"Types.Model\" }")
                    |> Expect.equal (Ok "{\"codecs\":{\"types\":[],\"check\":false,\"migrations\":\"Main.Model\",\"newVersion\":false}}")
        , test "build and dev write the migrations' codecs too" <|
            \_ ->
                run [ "dev" ] (section "{ \"migrations\": \"Types.Model\" }")
                    |> Expect.equal (Ok "{\"dev\":{\"migrations\":\"Types.Model\",\"port\":1234,\"proxy\":{}}}")
        , fails "--new-version needs a model" [ "codecs", "--new-version" ] Nothing "--new-version needs the model to keep versions of"
        , fails "and doesn't go with --check" [ "codecs", "--new-version", "--check" ] (section "{ \"migrations\": \"Types.Model\" }") "--check writes nothing, so it can't save a new version too."
        , fails "--check is for codecs" [ "build", "--check" ] Nothing "--check, --migrations and --new-version are for jorn codecs."
        , fails "and so is --new-version" [ "dev", "--new-version" ] Nothing "--check, --migrations and --new-version are for jorn codecs."
        , fails "codecs takes no other flags" [ "codecs", "--minify" ] Nothing "jorn codecs takes only types, --migrations, --new-version and --check."
        , fails "migrations is a name" [ "codecs" ] (section "{ \"migrations\": [\"Types.Model\"] }") "In the jorn section of package.json, migrations has to be a type, like \"Types.Model\"."
        , fails "codecs is a list of names" [ "codecs" ] (section "{ \"codecs\": \"Main.Model\" }") "In the jorn section of package.json, codecs has to be a list of types and modules"
        , fails "a port is a number" [ "dev", "--port", "http" ] Nothing "--port needs a number from 0 to 65535."
        , fails "that fits" [ "dev", "--port", "65536" ] Nothing "--port needs a number from 0 to 65535."
        , fails "a proxy has a path and an address" [ "dev", "--proxy", "/api" ] Nothing "--proxy needs a path and an address"
        , fails "with something before the =" [ "dev", "--proxy", "=http://localhost" ] Nothing "--proxy needs a path and an address"
        , describe "package.json's jorn section"
            [ test "has the settings" <|
                \_ ->
                    Command.settings (section "{ \"site\": \"src/Site.elm\", \"out\": \"public\", \"minify\": true, \"port\": 8000, \"proxy\": { \"/api\": \"http://localhost:3000/api\" } }")
                        |> Expect.equal
                            (Ok
                                { site = Just "src/Site.elm"
                                , out = Just "public"
                                , elm = Nothing
                                , minify = Just True
                                , host = Nothing
                                , port_ = Just 8000
                                , proxy = [ ( "/api", "http://localhost:3000/api" ) ]
                                , codecs = []
                                , migrations = Nothing
                                }
                            )
            , test "flags win over them, and proxies from both are kept" <|
                \_ ->
                    run [ "dev", "--port", "9000", "--proxy", "/api=http://localhost:4000/api" ]
                        (section "{ \"host\": \"127.0.0.1\", \"port\": 8000, \"proxy\": { \"/api\": \"http://localhost:3000/api\", \"/v1\": \"http://localhost:3000/v1\" } }")
                        |> Expect.equal (Ok "{\"dev\":{\"host\":\"127.0.0.1\",\"port\":9000,\"proxy\":{\"/api\":\"http://localhost:4000/api\",\"/v1\":\"http://localhost:3000/v1\"}}}")
            , test "build takes minify from them" <|
                \_ ->
                    run [ "build" ] (section "{ \"minify\": true, \"site\": \"src/Web.elm\" }")
                        |> Expect.equal (Ok "{\"build\":{\"site\":\"src/Web.elm\",\"minify\":true}}")
            , test "a package.json without one has no settings, and so does a project without a package.json" <|
                \_ ->
                    Expect.equal [ Ok "{\"dev\":{\"port\":1234,\"proxy\":{}}}", Ok "{\"dev\":{\"port\":1234,\"proxy\":{}}}" ]
                        [ run [ "dev" ] (Just "{ \"name\": \"site\" }"), run [ "dev" ] Nothing ]
            , fails "a setting jorn doesn't know is a mistake" [ "dev" ] (section "{ \"ports\": 80 }") "The jorn section of package.json has \"ports\", which jorn doesn't know. It takes site"
            , fails "so is one of the wrong type" [ "dev" ] (section "{ \"port\": \"80\" }") "In the jorn section of package.json, port has to be a number from 0 to 65535."
            , fails "or an empty one" [ "dev" ] (section "{ \"site\": \"\" }") "In the jorn section of package.json, site has to be a string."
            , fails "a proxy is an object from paths to addresses" [ "dev" ] (section "{ \"proxy\": [\"/api\"] }") "In the jorn section of package.json, proxy has to be an object"
            , fails "the section is an object" [ "dev" ] (section "[]") "The jorn section of package.json has to be an object"
            , fails "and package.json is JSON" [ "dev" ] (Just "{ \"jorn\": ") "package.json isn't JSON: "
            ]
        ]
