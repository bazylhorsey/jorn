module Cli.Command exposing (Command(..), Options, Settings, command, encode, settings, usage)

{-| What `jorn` was asked to do: its arguments, read with the `jorn` section
of the project's package.json, where flags win.
-}

import Json.Decode as Decode exposing (Decoder)
import Json.Encode as Encode exposing (Value)


usage : String
usage =
    """Usage: jorn build [site] [--out folder] [--elm command] [--minify]
       jorn dev [site] [--out folder] [--elm command] [--host name] [--port number] [--proxy path=address]
       jorn codecs [type ...] [--migrations type] [--new-version] [--check]

build writes the static site that site, a Jorn.Static program, describes
into a folder any static host can serve as it is. dev builds it, serves it,
and builds it again and reloads the page whenever a file changes. Run either
in the folder with your app's elm.json.

codecs writes JSON encoders and decoders for your types into generated/,
which elm.json's source-directories has to list, and TypeScript types for
the same JSON. A type is Module.Type, and a module stands for every type it
exposes. build and dev write them first, when package.json lists them.

With --migrations, it also keeps versions of a model in migrations/, which
source-directories has to list too, so that a model saved by an older
version of the app can still be read: Codecs.Migrations saves it with its
version, and reads it through the migrations from that version on.

  site            the site's Elm file (src/Site.elm if you leave it out)
  --out folder    where the site goes, replacing what's there (build)
  --elm command   the elm to compile with (the one npm installed, or elm)
  --minify        build: minify the compiled Elm and jorn.js, with terser
                  (found like elm: npm install terser), and stylesheets
                  built with Tailwind
  --host name     dev: the address to listen on (localhost)
  --port number   dev: the port to listen on (1234)
  --proxy path=address
                  dev: send requests under path to another server, like
                  /api=http://localhost:3000/api, websockets too. Give it
                  once for each path.
  --migrations type
                  codecs: the model to keep versions of, like Types.Model
  --new-version   codecs: save the model as a new version, if it changed
                  since the last one, with a migration from that one to
                  fill in. Run it before you deploy a change to the model.
  --check         codecs: write nothing, and fail if the files are out of
                  date, the model changed since its last version, or a
                  migration has a Debug.todo left, for CI

A stylesheet the site has that imports tailwindcss is built with the
Tailwind CLI (found like elm: npm install tailwindcss @tailwindcss/cli).

The same settings can go in a "jorn" section of the project's package.json,
like "jorn": { "port": 8000, "codecs": ["Main.Model"], "migrations":
"Types.Model" }, and flags and types given to codecs win over them.
"""


{-| What to do: show the usage, or build or serve a site. A mistake in the
arguments or the settings is an `Err`, with the usage when it's the
arguments'.
-}
type Command
    = Help
    | Build Options
    | Dev Options
    | Codecs { types : List String, check : Bool, migrations : Maybe String, newVersion : Bool }


{-| What `jorn build` and `jorn dev` are given. What's left out is up to them.
-}
type alias Options =
    { site : Maybe String
    , out : Maybe String
    , elm : Maybe String
    , minify : Bool
    , host : Maybe String
    , port_ : Maybe Int
    , proxy : List ( String, String )
    , codecs : List String
    , migrations : Maybe String
    }


{-| The `jorn` section of package.json.
-}
type alias Settings =
    { site : Maybe String
    , out : Maybe String
    , elm : Maybe String
    , minify : Maybe Bool
    , host : Maybe String
    , port_ : Maybe Int
    , proxy : List ( String, String )
    , codecs : List String
    , migrations : Maybe String
    }


noSettings : Settings
noSettings =
    { site = Nothing, out = Nothing, elm = Nothing, minify = Nothing, host = Nothing, port_ = Nothing, proxy = [], codecs = [], migrations = Nothing }



-- ARGUMENTS


type alias Flags =
    { out : Maybe String
    , elm : Maybe String
    , minify : Bool
    , host : Maybe String
    , port_ : Maybe String
    , proxy : List String
    , check : Bool
    , migrations : Maybe String
    , newVersion : Bool
    , help : Bool
    , positionals : List String
    }


{-| The command, from the arguments after `jorn` and the text of the
project's package.json, if it has one.
-}
command : List String -> Maybe String -> Result String Command
command args packageJson =
    case readFlags args emptyFlags of
        Err problem ->
            Err (problem ++ "\n\n" ++ usage)

        Ok flags ->
            if flags.help then
                Ok Help

            else
                case flags.positionals of
                    "codecs" :: types ->
                        codecsCommand types flags packageJson

                    [ name ] ->
                        withSettings name Nothing flags packageJson

                    [ name, site ] ->
                        withSettings name (Just site) flags packageJson

                    _ ->
                        Err usage


emptyFlags : Flags
emptyFlags =
    { out = Nothing, elm = Nothing, minify = False, host = Nothing, port_ = Nothing, proxy = [], check = False, migrations = Nothing, newVersion = False, help = False, positionals = [] }


codecsCommand : List String -> Flags -> Maybe String -> Result String Command
codecsCommand types flags packageJson =
    if flags.out /= Nothing || flags.elm /= Nothing || flags.minify || flags.host /= Nothing || flags.port_ /= Nothing || not (List.isEmpty flags.proxy) then
        Err ("jorn codecs takes only types, --migrations, --new-version and --check.\n\n" ++ usage)

    else if flags.check && flags.newVersion then
        Err ("--check writes nothing, so it can't save a new version too.\n\n" ++ usage)

    else
        settings packageJson
            |> Result.andThen
                (\config ->
                    let
                        migrations =
                            orElse config.migrations flags.migrations
                    in
                    if flags.newVersion && migrations == Nothing then
                        Err ("--new-version needs the model to keep versions of: --migrations Types.Model, or \"migrations\": \"Types.Model\" in the jorn section of package.json.\n\n" ++ usage)

                    else
                        Ok
                            (Codecs
                                { types =
                                    if List.isEmpty types then
                                        config.codecs

                                    else
                                        types
                                , check = flags.check
                                , migrations = migrations
                                , newVersion = flags.newVersion
                                }
                            )
                )


withSettings : String -> Maybe String -> Flags -> Maybe String -> Result String Command
withSettings name site flags packageJson =
    if name /= "build" && name /= "dev" then
        Err usage

    else
        Result.andThen (choose name site flags) (settings packageJson)


choose : String -> Maybe String -> Flags -> Settings -> Result String Command
choose name site flags config =
    let
        shared =
            { site = orElse config.site site
            , out = orElse config.out flags.out
            , elm = orElse config.elm flags.elm
            , minify = False
            , host = Nothing
            , port_ = Nothing
            , proxy = []
            , codecs = config.codecs
            , migrations = config.migrations
            }
    in
    if flags.check || flags.newVersion || flags.migrations /= Nothing then
        Err ("--check, --migrations and --new-version are for jorn codecs.\n\n" ++ usage)

    else if name == "build" then
        if flags.host /= Nothing || flags.port_ /= Nothing || not (List.isEmpty flags.proxy) then
            Err ("--host, --port and --proxy are for jorn dev.\n\n" ++ usage)

        else
            Ok (Build { shared | minify = flags.minify || Maybe.withDefault False config.minify })

    else if flags.minify then
        Err ("--minify is for jorn build.\n\n" ++ usage)

    else
        Result.map2
            (\port_ proxy -> Dev { shared | host = orElse config.host flags.host, port_ = Just port_, proxy = proxy })
            (case flags.port_ of
                Nothing ->
                    Ok (Maybe.withDefault 1234 config.port_)

                Just given ->
                    case String.toInt given of
                        Just number ->
                            if number >= 0 && number <= 65535 then
                                Ok number

                            else
                                Err ("--port needs a number from 0 to 65535.\n\n" ++ usage)

                        Nothing ->
                            Err ("--port needs a number from 0 to 65535.\n\n" ++ usage)
            )
            (List.foldl
                (\given -> Result.andThen (addProxy given))
                (Ok config.proxy)
                flags.proxy
            )


addProxy : String -> List ( String, String ) -> Result String (List ( String, String ))
addProxy given proxies =
    case String.indexes "=" given of
        at :: _ ->
            if at == 0 then
                Err ("--proxy needs a path and an address, like /api=http://localhost:3000/api.\n\n" ++ usage)

            else
                Ok (set (String.left at given) (String.dropLeft (at + 1) given) proxies)

        [] ->
            Err ("--proxy needs a path and an address, like /api=http://localhost:3000/api.\n\n" ++ usage)


{-| Set a key, in its place if it's there already.
-}
set : String -> String -> List ( String, String ) -> List ( String, String )
set key value pairs =
    if List.any (\( there, _ ) -> there == key) pairs then
        List.map
            (\( there, old ) ->
                if there == key then
                    ( there, value )

                else
                    ( there, old )
            )
            pairs

    else
        pairs ++ [ ( key, value ) ]


orElse : Maybe a -> Maybe a -> Maybe a
orElse fallback given =
    case given of
        Just _ ->
            given

        Nothing ->
            fallback


{-| Options are `--name value`, `--name=value` or, for a switch, `--name`.
Anything else is a positional, and so is everything after `--`.
-}
readFlags : List String -> Flags -> Result String Flags
readFlags args flags =
    case args of
        [] ->
            Ok flags

        "--" :: rest ->
            Ok { flags | positionals = flags.positionals ++ rest }

        arg :: rest ->
            if String.startsWith "--" arg then
                let
                    ( name, inline ) =
                        case String.indexes "=" arg of
                            at :: _ ->
                                ( String.slice 2 at arg, Just (String.dropLeft (at + 1) arg) )

                            [] ->
                                ( String.dropLeft 2 arg, Nothing )
                in
                option name inline rest flags

            else if arg == "-h" then
                readFlags rest { flags | help = True }

            else if String.startsWith "-" arg && arg /= "-" then
                Err ("Unknown option '" ++ arg ++ "'.")

            else
                readFlags rest { flags | positionals = flags.positionals ++ [ arg ] }


option : String -> Maybe String -> List String -> Flags -> Result String Flags
option name inline rest flags =
    let
        switch on =
            case inline of
                Nothing ->
                    readFlags rest (on flags)

                Just _ ->
                    Err ("Option '--" ++ name ++ "' takes no value.")

        text on =
            case ( inline, rest ) of
                ( Just value, _ ) ->
                    readFlags rest (on value flags)

                ( Nothing, value :: after ) ->
                    if String.startsWith "-" value then
                        Err ("Option '--" ++ name ++ " <value>' needs a value, and " ++ value ++ " looks like an option. Give it as --" ++ name ++ "=" ++ value ++ " if it's the value.")

                    else
                        readFlags after (on value flags)

                ( Nothing, [] ) ->
                    Err ("Option '--" ++ name ++ " <value>' needs a value.")
    in
    case name of
        "out" ->
            text (\value given -> { given | out = Just value })

        "elm" ->
            text (\value given -> { given | elm = Just value })

        "host" ->
            text (\value given -> { given | host = Just value })

        "port" ->
            text (\value given -> { given | port_ = Just value })

        "proxy" ->
            text (\value given -> { given | proxy = given.proxy ++ [ value ] })

        "migrations" ->
            text (\value given -> { given | migrations = Just value })

        "new-version" ->
            switch (\given -> { given | newVersion = True })

        "minify" ->
            switch (\given -> { given | minify = True })

        "check" ->
            switch (\given -> { given | check = True })

        "help" ->
            switch (\given -> { given | help = True })

        _ ->
            Err ("Unknown option '--" ++ name ++ "'.")



-- SETTINGS


{-| The `jorn` section of package.json, checked. A project with no
package.json, or none with a `jorn` section, has no settings.
-}
settings : Maybe String -> Result String Settings
settings packageJson =
    case packageJson of
        Nothing ->
            Ok noSettings

        Just text ->
            case Decode.decodeString (Decode.maybe (Decode.field "jorn" Decode.value)) text of
                Err error ->
                    Err ("package.json isn't JSON: " ++ jsonProblem error)

                Ok Nothing ->
                    Ok noSettings

                Ok (Just section) ->
                    case Decode.decodeValue (Decode.keyValuePairs Decode.value) section of
                        Ok pairs ->
                            List.foldl (\pair -> Result.andThen (setting pair)) (Ok noSettings) pairs

                        Err _ ->
                            Err notObject


notObject : String
notObject =
    "The jorn section of package.json has to be an object, like { \"port\": 1234 }."


jsonProblem : Decode.Error -> String
jsonProblem error =
    case error of
        Decode.Failure problem _ ->
            String.replace "This is not valid JSON! " "" problem

        _ ->
            Decode.errorToString error


setting : ( String, Value ) -> Settings -> Result String Settings
setting ( key, value ) config =
    let
        read : Decoder a -> String -> (a -> Settings) -> Result String Settings
        read decoder what put =
            case Decode.decodeValue decoder value of
                Ok decoded ->
                    Ok (put decoded)

                Err _ ->
                    Err ("In the jorn section of package.json, " ++ key ++ " has to be " ++ what ++ ".")

        name =
            Decode.string
                |> Decode.andThen
                    (\text ->
                        if text == "" then
                            Decode.fail "empty"

                        else
                            Decode.succeed text
                    )
    in
    case key of
        "site" ->
            read name "a string" (\text -> { config | site = Just text })

        "out" ->
            read name "a string" (\text -> { config | out = Just text })

        "elm" ->
            read name "a string" (\text -> { config | elm = Just text })

        "host" ->
            read name "a string" (\text -> { config | host = Just text })

        "minify" ->
            read Decode.bool "true or false" (\on -> { config | minify = Just on })

        "port" ->
            read
                (Decode.int
                    |> Decode.andThen
                        (\number ->
                            if number >= 0 && number <= 65535 then
                                Decode.succeed number

                            else
                                Decode.fail "out of range"
                        )
                )
                "a number from 0 to 65535"
                (\number -> { config | port_ = Just number })

        "codecs" ->
            read (Decode.list name)
                "a list of types and modules, like [\"Main.Model\"]"
                (\types -> { config | codecs = types })

        "migrations" ->
            read name "a type, like \"Types.Model\"" (\model -> { config | migrations = Just model })

        "proxy" ->
            read (Decode.keyValuePairs Decode.string)
                "an object from paths to addresses, like { \"/api\": \"http://localhost:3000/api\" }"
                (\pairs -> { config | proxy = pairs })

        _ ->
            Err
                ("The jorn section of package.json has "
                    ++ Encode.encode 0 (Encode.string key)
                    ++ ", which jorn doesn't know. It takes site, out, elm, minify, host, port, proxy, codecs and migrations."
                )



-- ENCODING


encode : Command -> Value
encode given =
    case given of
        Help ->
            Encode.object [ ( "help", Encode.string usage ) ]

        Build options ->
            Encode.object [ ( "build", encodeOptions options [ ( "minify", Encode.bool options.minify ) ] ) ]

        Codecs { types, check, migrations, newVersion } ->
            Encode.object
                [ ( "codecs"
                  , Encode.object
                        ([ ( "types", Encode.list Encode.string types ), ( "check", Encode.bool check ) ]
                            ++ (case migrations of
                                    Just model ->
                                        [ ( "migrations", Encode.string model ), ( "newVersion", Encode.bool newVersion ) ]

                                    Nothing ->
                                        []
                               )
                        )
                  )
                ]

        Dev options ->
            Encode.object
                [ ( "dev"
                  , encodeOptions options
                        (List.filterMap identity
                            [ Maybe.map (\host -> ( "host", Encode.string host )) options.host
                            , Maybe.map (\port_ -> ( "port", Encode.int port_ )) options.port_
                            ]
                            ++ [ ( "proxy", Encode.object (List.map (Tuple.mapSecond Encode.string) options.proxy) ) ]
                        )
                  )
                ]


encodeOptions : Options -> List ( String, Value ) -> Value
encodeOptions options more =
    Encode.object
        (List.filterMap identity
            [ Maybe.map (\site -> ( "site", Encode.string site )) options.site
            , Maybe.map (\out -> ( "out", Encode.string out )) options.out
            , Maybe.map (\elm -> ( "elm", Encode.string elm )) options.elm
            ]
            ++ (if List.isEmpty options.codecs then
                    []

                else
                    [ ( "codecs", Encode.list Encode.string options.codecs ) ]
               )
            ++ (case options.migrations of
                    Just model ->
                        [ ( "migrations", Encode.string model ) ]

                    Nothing ->
                        []
               )
            ++ more
        )
