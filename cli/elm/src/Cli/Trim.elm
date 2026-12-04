module Cli.Trim exposing (File, Trimmed, trim)

{-| jorn.js with only the functions a site imports still exported, so that
terser leaves out the rest, unless it can't tell what the site uses. And
what to say about it.
-}

import Regex exposing (Regex)
import Set exposing (Set)


{-| A file of the site that can import from jorn.js, by its name in the site.
-}
type alias File =
    { name : String, html : Bool, text : String }


type alias Trimmed =
    { text : String, note : String }


trim : String -> List File -> Trimmed
trim source files =
    let
        whole why =
            { text = source, note = "whole, since " ++ why }

        read file found =
            case found of
                Err why ->
                    Err why

                Ok names ->
                    if not (Regex.contains mention file.text) then
                        Ok names

                    else
                        case
                            (if file.html then
                                readPage

                             else
                                readScript
                            )
                                file.text
                                names
                        of
                            Just more ->
                                Ok more

                            Nothing ->
                                Err (file.name ++ " loads it without naming what it uses")
    in
    case List.foldl read (Ok Set.empty) files of
        Err why ->
            whole why

        Ok names ->
            if Set.isEmpty names then
                whole "nothing in the site imports from it"

            else
                let
                    exported =
                        List.filterMap (.submatches >> List.head >> Maybe.andThen identity) (Regex.find exportedFunction source)

                    unknown =
                        Set.toList names |> List.filter (\name -> not (List.member name exported))
                in
                if not (List.isEmpty unknown) then
                    whole ("the site imports " ++ String.join ", " unknown ++ " from it, which it doesn't have")

                else if List.length (Regex.find anyExport source) /= List.length exported then
                    -- Any other kind of export could be what a page uses.
                    whole "it exports something jorn build can't take out"

                else
                    { text =
                        Regex.replace exportedDeclaration
                            (\match ->
                                case match.submatches of
                                    [ Just declaration, Just name ] ->
                                        if Set.member name names then
                                            match.match

                                        else
                                            declaration

                                    _ ->
                                        match.match
                            )
                            source
                    , note = "with only what the site imports from it: " ++ String.join ", " (List.filter (\name -> Set.member name names) exported)
                    }


{-| Add what a script imports from jorn.js to `names`. Nothing when it refers
to jorn.js in any other way, which could use any of it.
-}
readScript : String -> Set String -> Maybe (Set String)
readScript code names =
    let
        fromJorn match =
            case match.submatches of
                [ _, Just from ] ->
                    Regex.contains mention from

                _ ->
                    False

        imports =
            Regex.find namedImport code |> List.filter fromJorn

        rest =
            Regex.replace namedImport
                (\match ->
                    if fromJorn match then
                        ""

                    else
                        match.match
                )
                code

        items =
            List.concatMap
                (\match ->
                    case match.submatches of
                        (Just list) :: _ ->
                            String.split "," (Regex.replace comment (\_ -> "") list)

                        _ ->
                            []
                )
                imports

        add item found =
            case Regex.findAtMost 1 importedName item |> List.head |> Maybe.andThen (.submatches >> List.head) of
                Just (Just name) ->
                    Maybe.map (Set.insert (unquote name)) found

                _ ->
                    if String.trim item == "" then
                        found

                    else
                        Nothing
    in
    if Regex.contains mention rest then
        Nothing

    else
        List.foldl add (Just names) items


unquote : String -> String
unquote name =
    if String.startsWith "\"" name || String.startsWith "'" name then
        String.slice 1 -1 name

    else
        name


{-| The same for a page, or any HTML: the code in its scripts, and in its
tags' attributes. Text is only text. A link's `href` only fetches the file,
as a `modulepreload` of jorn.js does, so that's fine too.
-}
readPage : String -> Set String -> Maybe (Set String)
readPage html names =
    case Regex.findAtMost 1 startTag html of
        [] ->
            Just names

        tag :: _ ->
            let
                after =
                    String.dropLeft (tag.index + String.length tag.match) html
            in
            case tag.submatches of
                [ Just tagName, attributes ] ->
                    let
                        name =
                            String.toLower tagName

                        given =
                            Maybe.withDefault "" attributes

                        checked =
                            if name == "link" then
                                Regex.replace linkHref (\_ -> "") given

                            else
                                given
                    in
                    if Regex.contains mention checked then
                        Nothing

                    else if name == "script" then
                        let
                            code =
                                case Regex.findAtMost 1 scriptEnd after of
                                    found :: _ ->
                                        String.left found.index after

                                    [] ->
                                        after
                        in
                        case readScript code names of
                            Just more ->
                                readPage (String.dropLeft (String.length code) after) more

                            Nothing ->
                                Nothing

                    else
                        readPage after names

                _ ->
                    readPage after names



-- PATTERNS


regex : String -> Regex
regex =
    Regex.fromString >> Maybe.withDefault Regex.never


lines : String -> Regex
lines =
    Regex.fromStringWith { caseInsensitive = False, multiline = True } >> Maybe.withDefault Regex.never


anyCase : String -> Regex
anyCase =
    Regex.fromStringWith { caseInsensitive = True, multiline = False } >> Maybe.withDefault Regex.never


{-| jorn.js, however a page or script refers to it: "/jorn.js",
"./jorn.js?v=..." or "<https://you.github.io/project/jorn.js">.
-}
mention : Regex
mention =
    anyCase "jorn\\.js"


{-| `import { a, b as c } from "..."`, or the same with `export`.
-}
namedImport : Regex
namedImport =
    regex "\\b(?:import|export)\\s*\\{([^{}]*)\\}\\s*from\\s*(\"[^\"\\r\\n]*\"|'[^'\\r\\n]*')"


{-| One name in that list: `a`, `b as c` or `"a" as c`.
-}
importedName : Regex
importedName =
    regex "^\\s*([\\w$]+|\"[^\"]*\"|'[^']*')(?:\\s+as\\s+[\\w$]+)?\\s*$"


comment : Regex
comment =
    regex "/\\*[\\s\\S]*?\\*/|//[^\\r\\n]*"


{-| A start tag and its attributes, where a quoted value can hold a `>`.
-}
startTag : Regex
startTag =
    anyCase "<([a-z][^\\s/>]*)((?:[^>\"']|\"[^\"]*\"|'[^']*')*)>"


linkHref : Regex
linkHref =
    anyCase "\\shref\\s*=\\s*(\"[^\"]*\"|'[^']*'|[^\\s\"'>]+)"


scriptEnd : Regex
scriptEnd =
    anyCase "</script"


exportedFunction : Regex
exportedFunction =
    lines "^export function (\\w+)\\b"


exportedDeclaration : Regex
exportedDeclaration =
    lines "^export (function (\\w+)\\b)"


anyExport : Regex
anyExport =
    lines "^[ \\t]*export\\b"
