module Cli.Dev exposing (Proxy, encode, proxies, types)

{-| What `jorn dev` needs to know before it serves: where its proxies send
requests, and the content type of each kind of file.
-}

import Json.Encode as Encode exposing (Value)


type alias Proxy =
    { from : String, to : String }


{-| The paths to send elsewhere, longest first, so `/api/v2` wins over
`/api`, each with the address it sends to.
-}
proxies : List ( String, String ) -> Result String (List Proxy)
proxies given =
    List.foldr (\pair -> Result.map2 (::) (proxy pair)) (Ok []) given
        |> Result.map (List.sortBy (\each -> negate (String.length each.from)))


proxy : ( String, String ) -> Result String Proxy
proxy ( from, to ) =
    if not (String.startsWith "/" from) then
        Err ("A proxy's path starts with a slash, like \"/api\". " ++ quote from ++ " doesn't.")

    else
        case address to of
            Ok () ->
                Ok
                    { from =
                        if String.length from > 1 then
                            trimSlashes from

                        else
                            from
                    , to = to
                    }

            Err NotHttp ->
                Err ("The proxy for " ++ from ++ " needs an http or https address. " ++ quote to ++ " isn't one.")

            Err NotAddress ->
                Err ("The proxy for " ++ from ++ " needs an address like http://localhost:3000" ++ from ++ ". " ++ quote to ++ " isn't one.")


type Problem
    = NotHttp
    | NotAddress


{-| Whether `to` is an http or https address with a host, and a port that
fits, if it has one.
-}
address : String -> Result Problem ()
address to =
    case String.indexes ":" to of
        [] ->
            Err NotAddress

        colon :: _ ->
            let
                scheme =
                    String.toLower (String.left colon to)

                rest =
                    String.dropLeft (colon + 1) to

                authority =
                    String.dropLeft 2 rest
                        |> cutAt [ "/", "?", "#" ]
                        |> (\text ->
                                case List.reverse (String.indexes "@" text) of
                                    at :: _ ->
                                        String.dropLeft (at + 1) text

                                    [] ->
                                        text
                           )

                ( host, port_ ) =
                    if String.startsWith "[" authority then
                        case String.indexes "]" authority of
                            end :: _ ->
                                ( String.left (end + 1) authority, String.dropLeft (end + 1) authority )

                            [] ->
                                ( "", "" )

                    else
                        case String.indexes ":" authority of
                            at :: _ ->
                                ( String.left at authority, String.dropLeft at authority )

                            [] ->
                                ( authority, "" )

                portFits =
                    case port_ of
                        "" ->
                            True

                        ":" ->
                            True

                        _ ->
                            String.all Char.isDigit (String.dropLeft 1 port_)
                                && (String.toInt (String.dropLeft 1 port_) |> Maybe.map (\number -> number <= 65535) |> Maybe.withDefault False)
            in
            if not (String.all isSchemeChar scheme) || String.isEmpty scheme then
                Err NotAddress

            else if scheme /= "http" && scheme /= "https" then
                Err NotHttp

            else if not (String.startsWith "//" rest) || String.any isSpace to || host == "" || host == "[]" || not portFits then
                Err NotAddress

            else
                Ok ()


cutAt : List String -> String -> String
cutAt stops text =
    List.concatMap (\stop -> String.indexes stop text) stops
        |> List.minimum
        |> Maybe.map (\at -> String.left at text)
        |> Maybe.withDefault text


isSchemeChar : Char -> Bool
isSchemeChar c =
    Char.isAlphaNum c || c == '+' || c == '-' || c == '.'


isSpace : Char -> Bool
isSpace c =
    c == ' ' || c == '\t' || c == '\n' || c == '\u{000D}'


trimSlashes : String -> String
trimSlashes text =
    if String.endsWith "/" text then
        trimSlashes (String.dropRight 1 text)

    else
        text


quote : String -> String
quote text =
    Encode.encode 0 (Encode.string text)


{-| The content type of each kind of file the server sends, by extension.
-}
types : List ( String, String )
types =
    [ ( ".html", "text/html; charset=utf-8" )
    , ( ".js", "text/javascript; charset=utf-8" )
    , ( ".mjs", "text/javascript; charset=utf-8" )
    , ( ".css", "text/css; charset=utf-8" )
    , ( ".json", "application/json" )
    , ( ".xml", "application/xml" )
    , ( ".txt", "text/plain; charset=utf-8" )
    , ( ".svg", "image/svg+xml" )
    , ( ".png", "image/png" )
    , ( ".jpg", "image/jpeg" )
    , ( ".jpeg", "image/jpeg" )
    , ( ".gif", "image/gif" )
    , ( ".webp", "image/webp" )
    , ( ".avif", "image/avif" )
    , ( ".ico", "image/x-icon" )
    , ( ".woff", "font/woff" )
    , ( ".woff2", "font/woff2" )
    , ( ".pdf", "application/pdf" )
    , ( ".webmanifest", "application/manifest+json" )
    ]


encode : List Proxy -> Value
encode found =
    Encode.object
        [ ( "proxies", Encode.list (\each -> Encode.object [ ( "from", Encode.string each.from ), ( "to", Encode.string each.to ) ]) found )
        , ( "types", Encode.object (List.map (Tuple.mapSecond Encode.string) types) )
        ]
