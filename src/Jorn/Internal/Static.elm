module Jorn.Internal.Static exposing (Stamp, combine, sitePath, stampedDocument, version)

{-| The parts of a static build that don't need Node: checking paths and
turning them into file names, and adding the hashes of scripts and
stylesheets to the URLs in a page.
-}

import Dict exposing (Dict)
import Jorn.Element
import Jorn.Internal.Vdom as Vdom exposing (Element)
import Json.Encode as Encode
import Url


{-| A path from the site's root, like `"/posts/hello"`, as the names of the
folders and file it's written to. Escapes are decoded, so `"/caf%C3%A9"` is
written to `café`. A path that could leave the site, or that a file system
can't hold, is a mistake.
-}
sitePath : String -> String -> Result String (List String)
sitePath what path =
    if not (String.startsWith "/" path) || String.startsWith "//" path then
        Err (capitalize what ++ " needs a path from the site's root, which starts with one /, not " ++ Encode.encode 0 (Encode.string path) ++ ".")

    else if String.any (\c -> c == '?' || c == '#' || c == '\\') path then
        Err (capitalize what ++ " has a path with a query, a fragment or a backslash: " ++ path)

    else
        let
            parts =
                String.split "/" (String.dropLeft 1 path)

            named =
                if List.reverse parts |> List.head |> (==) (Just "") then
                    List.take (List.length parts - 1) parts

                else
                    parts

            leaves =
                capitalize what ++ " has a path that would leave the site, or has an empty part: " ++ path
        in
        combine
            (List.map
                (\part ->
                    case Url.percentDecode part of
                        Just name ->
                            if name == "" || name == "." || name == ".." || String.any (\c -> c == '/' || c == '\\' || c == '\u{0000}') name then
                                Err leaves

                            else
                                Ok name

                        Nothing ->
                            Err leaves
                )
                named
            )


capitalize : String -> String
capitalize text =
    String.toUpper (String.left 1 text) ++ String.dropLeft 1 text


combine : List (Result e a) -> Result e (List a)
combine results =
    List.foldr (Result.map2 (::)) (Ok []) results


{-| What becomes of a URL in a page: the same URL, the URL with its file's
hash added, or a mistake, for a script or stylesheet the site doesn't have.
-}
type alias Stamp =
    String -> Result String String


{-| Add `?v=` and the hash of the file to a URL that refers to one of the
site's scripts or stylesheets from the root. Anything else stays as it is.
-}
version : String -> Dict String String -> Stamp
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


{-| Files whose URLs get a hash of their contents. Fonts and images keep
their URLs, so a preload and the stylesheet that uses the file still agree.
-}
versioned : String -> Bool
versioned path =
    String.endsWith ".js" path || String.endsWith ".mjs" path || String.endsWith ".css" path


{-| A page as HTML, with every URL stamped, and the URLs that are mistakes,
each once, in the order they first appear.
-}
stampedDocument : Stamp -> Element msg -> ( String, List String )
stampedDocument stamp document =
    let
        ( stamped, missing ) =
            stampElement stamp document []
    in
    ( Jorn.Element.toDocumentString stamped, unique (List.reverse missing) )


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


stampElement : Stamp -> Element msg -> List String -> ( Element msg, List String )
stampElement stamp element missing =
    case element of
        Vdom.Element namespace tag closing attributes children ->
            let
                ( stampedAttributes, afterAttributes ) =
                    mapWith (stampAttribute stamp) attributes missing

                inside =
                    if tag == "script" || tag == "style" then
                        stampRawText stamp

                    else
                        stampElement stamp

                ( stampedChildren, afterChildren ) =
                    mapWith inside children afterAttributes
            in
            ( Vdom.Element namespace tag closing stampedAttributes stampedChildren, afterChildren )

        Vdom.Raw namespace tag attributes html ->
            let
                ( stampedAttributes, afterAttributes ) =
                    mapWith (stampAttribute stamp) attributes missing
            in
            ( Vdom.Raw namespace tag stampedAttributes html, afterAttributes )

        Vdom.Text _ ->
            ( element, missing )

        -- elm/html's own nodes can't be looked into, so their URLs stay as
        -- they are.
        Vdom.Foreign _ ->
            ( element, missing )

        Vdom.Fragment children ->
            Tuple.mapFirst Vdom.Fragment (mapWith (stampElement stamp) children missing)

        Vdom.Keyed key wrapped ->
            Tuple.mapFirst (Vdom.Keyed key) (stampElement stamp wrapped missing)

        Vdom.Memo key build ->
            let
                ( built, afterBuilt ) =
                    stampElement stamp (build ()) missing
            in
            ( Vdom.Memo key (\() -> built), afterBuilt )


{-| Text in a `script` or `style`: each path in quotes, like the one in an
`import`, is a URL.
-}
stampRawText : Stamp -> Element msg -> List String -> ( Element msg, List String )
stampRawText stamp element missing =
    case element of
        Vdom.Text text ->
            Tuple.mapFirst Vdom.Text (stampQuoted stamp (String.toList text) [] missing)

        Vdom.Fragment children ->
            Tuple.mapFirst Vdom.Fragment (mapWith (stampRawText stamp) children missing)

        Vdom.Keyed key wrapped ->
            Tuple.mapFirst (Vdom.Keyed key) (stampRawText stamp wrapped missing)

        _ ->
            stampElement stamp element missing


stampAttribute : Stamp -> Vdom.Attribute kind msg -> List String -> ( Vdom.Attribute kind msg, List String )
stampAttribute stamp attribute missing =
    case attribute of
        Vdom.Attr name value ->
            if name == "src" || name == "href" then
                case stamp value of
                    Ok stamped ->
                        ( Vdom.Attr name stamped, missing )

                    Err ref ->
                        ( attribute, ref :: missing )

            else
                ( attribute, missing )

        Vdom.Options options wrapped ->
            Tuple.mapFirst (Vdom.Options options) (stampAttribute stamp wrapped missing)

        _ ->
            ( attribute, missing )


{-| Find each path from the root in double, single or back quotes, which
ends at its closing quote and holds no other quote or whitespace, and stamp
it. Text is a list of characters, and `done` the text so far, backwards.
-}
stampQuoted : Stamp -> List Char -> List String -> List String -> ( String, List String )
stampQuoted stamp text done missing =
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
                                    case stamp ref of
                                        Ok new ->
                                            ( new, missing )

                                        Err _ ->
                                            ( ref, ref :: missing )
                            in
                            stampQuoted stamp remaining (String.fromChar quote :: stamped :: String.fromChar quote :: done) nowMissing

                        else
                            stampQuoted stamp rest (String.fromChar quote :: done) missing

                    [] ->
                        stampQuoted stamp rest (String.fromChar quote :: done) missing

            else
                stampQuoted stamp rest (String.fromChar quote :: done) missing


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


mapWith : (a -> List String -> ( a, List String )) -> List a -> List String -> ( List a, List String )
mapWith f items missing =
    List.foldl
        (\item ( acc, m ) ->
            let
                ( new, nowMissing ) =
                    f item m
            in
            ( new :: acc, nowMissing )
        )
        ( [], missing )
        items
        |> Tuple.mapFirst List.reverse
