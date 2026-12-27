module Cli.Stamp exposing (Stamped, stamp)

{-| The hashes of the site's scripts and stylesheets, added to the URLs in a
script `jorn build` compiles from TypeScript, as `Jorn.Static` adds them to
the quoted paths in a page's inline scripts. So `import { start } from
"/jorn.js"` in a compiled script loads the jorn.js the page was built with,
not one a browser kept from before.
-}

import Dict exposing (Dict)
import Url


{-| The script with its URLs stamped, and the ones it refers to that the
site doesn't have, each once, in the order they first appear.
-}
type alias Stamped =
    { text : String, missing : List String }


{-| Stamp every path from the root, in double, single or back quotes, that
ends at its closing quote and holds no other quote or whitespace. `base` is
the path the site is served from, and `hashes` the hash of each of its
files, by name.
-}
stamp : String -> Dict String String -> String -> Stamped
stamp base hashes text =
    let
        ( stamped, missing ) =
            quoted (version base hashes) (String.toList text) [] []
    in
    { text = stamped, missing = unique (List.reverse missing) }


{-| A URL with `?v=` and its file's hash added, if it refers to one of the
site's scripts or stylesheets from the root. Anything else stays as it is.
-}
version : String -> Dict String String -> String -> Result String String
version base hashes ref =
    if not (String.startsWith "/" ref) || String.startsWith "//" ref || String.any (\c -> c == '?' || c == '#' || c == '&') ref || not (versioned ref) then
        Ok ref

    else
        let
            path =
                if String.startsWith base ref then
                    String.dropLeft (String.length base) ref
                        |> String.split "/"
                        |> List.map Url.percentDecode
                        |> List.foldr (Maybe.map2 (::)) (Just [])
                        |> Maybe.map (String.join "/")

                else
                    Nothing
        in
        case Maybe.andThen (\found -> Dict.get found hashes) path of
            Just hash ->
                Ok (ref ++ "?v=" ++ hash)

            Nothing ->
                Err ref


versioned : String -> Bool
versioned path =
    String.endsWith ".js" path || String.endsWith ".mjs" path || String.endsWith ".css" path


quoted : (String -> Result String String) -> List Char -> List String -> List String -> ( String, List String )
quoted stamper text done missing =
    case text of
        [] ->
            ( String.concat (List.reverse done), missing )

        quote :: rest ->
            if isQuote quote && List.head rest == Just '/' then
                let
                    ( path, after ) =
                        span (\c -> not (isQuote c || isSpace c)) rest
                in
                case after of
                    closing :: remaining ->
                        if closing == quote then
                            let
                                ref =
                                    String.fromList path

                                ( stamped, nowMissing ) =
                                    case stamper ref of
                                        Ok new ->
                                            ( new, missing )

                                        Err _ ->
                                            ( ref, ref :: missing )
                            in
                            quoted stamper remaining (String.fromChar quote :: stamped :: String.fromChar quote :: done) nowMissing

                        else
                            quoted stamper rest (String.fromChar quote :: done) missing

                    [] ->
                        quoted stamper rest (String.fromChar quote :: done) missing

            else
                quoted stamper rest (String.fromChar quote :: done) missing


isQuote : Char -> Bool
isQuote c =
    c == '"' || c == '\'' || c == '`'


isSpace : Char -> Bool
isSpace c =
    c == ' ' || c == '\t' || c == '\n' || c == '\u{000D}' || c == '\u{000C}' || c == '\u{000B}' || c == '\u{00A0}' || c == '\u{FEFF}' || c == '\u{2028}' || c == '\u{2029}'


span : (Char -> Bool) -> List Char -> ( List Char, List Char )
span keep chars =
    let
        go taken rest =
            case rest of
                c :: more ->
                    if keep c then
                        go (c :: taken) more

                    else
                        ( List.reverse taken, rest )

                [] ->
                    ( List.reverse taken, [] )
    in
    go [] chars


unique : List String -> List String
unique items =
    List.foldl
        (\item acc ->
            if List.member item acc then
                acc

            else
                acc ++ [ item ]
        )
        []
        items
