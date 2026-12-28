module Cli.Plan exposing (Copy, Description, Facts, Plan, Rendered, Source(..), Step, StepKind(..), description, encodePlan, encodeRendered, encodeSources, plan, rendered, sources, typeScript)

{-| What `jorn build` does with what a site sends: checks that it's a site,
then checks every source against what's on disk and that no two things go
in the same place, and lists what goes where.
-}

import Dict exposing (Dict)
import Json.Decode as Decode exposing (Decoder)
import Json.Encode as Encode exposing (Value)
import Regex


{-| What a site sent about itself, the first time it ran. Its paths are
already checked, and turned into file names. `base` is the path the site is
served from, like `"/"` or `"/project/"`.
-}
type alias Description =
    { pages : List { path : String, to : List String }
    , assets : List Asset
    , base : String
    }


type alias Asset =
    { to : List String, source : Source }


type Source
    = CopyFrom { from : String, folder : Bool }
    | CompileFrom String
    | Text { path : String, text : String }
    | Unknown Value


{-| What's on disk for a source the site copies or compiles. `holdsOut` is
whether the site's folder is it or inside it, `inOut` whether it's inside
the site's folder, and for a folder, `files` are the files in it.
-}
type alias Facts =
    { found : Bool
    , folder : Bool
    , name : String
    , files : List (List String)
    , holdsOut : Bool
    , inOut : Bool
    }


{-| A source to copy, and where from: a folder's file has the names from the
folder in `file`.
-}
type alias Copy =
    { from : String, file : List String }


type StepKind
    = CopyStep Copy
    | CompileStep String
    | TextStep String
    | Patcher


{-| One file of the site. `scan` says whether it can import from jorn.js:
HTML and scripts that are copied or written, and TypeScript that's compiled.
-}
type alias Step =
    { to : List String, kind : StepKind, scan : Bool }


type alias Plan =
    { steps : List Step
    , pages : List (List String)
    , base : String
    }


{-| The site's first answer, if it's a site. The site reports its own
mistakes, like a page path that would leave the site.
-}
description : String -> Value -> Result String Description
description site message =
    answer site
        (Decode.field "site"
            (Decode.map3 Description
                (Decode.field "pages" (Decode.list (Decode.map2 (\path to -> { path = path, to = to }) (Decode.field "path" Decode.string) names)))
                (Decode.field "assets" (Decode.list asset))
                (Decode.oneOf [ Decode.field "base" Decode.string, Decode.succeed "/" ])
                |> Decode.andThen (\found -> Decode.field "url" Decode.string |> Decode.map (\_ -> found))
            )
        )
        message


names : Decoder (List String)
names =
    Decode.field "to" (Decode.list Decode.string)


asset : Decoder Asset
asset =
    Decode.map2 Asset
        names
        (Decode.oneOf
            [ Decode.map2 (\from folder -> CopyFrom { from = from, folder = folder })
                (Decode.field "copy" Decode.string)
                (Decode.oneOf [ Decode.field "folder" Decode.bool, Decode.succeed False ])
            , Decode.map CompileFrom (Decode.field "compile" Decode.string)
            , Decode.map2 (\path text -> Text { path = path, text = text })
                (Decode.oneOf [ Decode.field "path" Decode.string, Decode.succeed "" ])
                (Decode.field "text" Decode.string)
            , Decode.map Unknown Decode.value
            ]
        )


{-| The pages, rendered, the second time it ran.
-}
type alias Rendered =
    { pages : List { to : List String, html : String }, warnings : List String }


rendered : String -> Value -> Result String Rendered
rendered site message =
    answer site
        (Decode.map2 Rendered
            (Decode.field "pages" (Decode.list (Decode.map2 (\to html -> { to = to, html = html }) names (Decode.field "html" Decode.string))))
            (Decode.field "warnings" (Decode.list Decode.string))
        )
        message


answer : String -> Decoder a -> Value -> Result String a
answer site decoder message =
    case Decode.decodeValue (Decode.field "error" Decode.string) message of
        Ok problem ->
            Err problem

        Err _ ->
            Decode.decodeValue decoder message
                |> Result.mapError (\_ -> site ++ " didn't send a site. Its main should be Static.site.")


{-| What the site copies and compiles, for what's on disk to be looked up.
-}
sources : Description -> { copies : List String, compiles : List String }
sources found =
    { copies =
        List.filterMap
            (\each ->
                case each.source of
                    CopyFrom { from } ->
                        Just from

                    _ ->
                        Nothing
            )
            found.assets
    , compiles =
        List.filterMap
            (\each ->
                case each.source of
                    CompileFrom from ->
                        Just from

                    _ ->
                        Nothing
            )
            found.assets
    }


{-| Two things in one place is a mistake, even when only the case of the
name differs, since some file systems don't tell those apart. So is a thing
inside a file. What each place holds is said in what it was claimed for.
-}
type alias Claims =
    { files : Dict String String, folders : Dict String String }


claim : List String -> String -> Claims -> Result String Claims
claim to what claims =
    let
        path =
            String.join "/" to

        key =
            String.toLower path

        there =
            case Dict.get key claims.files of
                Just found ->
                    Just found

                Nothing ->
                    Dict.get key claims.folders
    in
    case there of
        Just found ->
            Err (capitalize what ++ " and " ++ found ++ " both go to " ++ path ++ ".")

        Nothing ->
            List.range 1 (List.length to - 1)
                |> List.foldl
                    (\n -> Result.andThen (claimFolder (String.join "/" (List.take n to)) what))
                    (Ok claims)
                |> Result.map (\claimed -> { claimed | files = Dict.insert key what claimed.files })


claimFolder : String -> String -> Claims -> Result String Claims
claimFolder folder what claims =
    let
        key =
            String.toLower folder
    in
    case Dict.get key claims.files of
        Just file ->
            Err (capitalize what ++ " goes in " ++ folder ++ ", which is a file from " ++ file ++ ".")

        Nothing ->
            if Dict.member key claims.folders then
                Ok claims

            else
                Ok { claims | folders = Dict.insert key what claims.folders }


{-| Check every source, and that no two things go in the same place, and
list what goes where. `out` is the site's folder as it was given. Pages are
written last, once the files they refer to are there to hash.
-}
plan : String -> Dict String Facts -> Dict String Facts -> Description -> Result String Plan
plan out copies compiles found =
    let
        missing =
            { found = False, folder = False, name = "", files = [], holdsOut = False, inOut = False }

        add : Asset -> ( Claims, List Step ) -> Result String ( Claims, List Step )
        add each ( claims, steps ) =
            let
                to =
                    each.to

                put target kind what =
                    claim target what claims
                        |> Result.map (\claimed -> ( claimed, { to = target, kind = kind, scan = scannable kind target } :: steps ))
            in
            case each.source of
                CopyFrom { from, folder } ->
                    let
                        facts =
                            Dict.get from copies |> Maybe.withDefault missing
                    in
                    if not facts.found then
                        Err ("There's no " ++ from ++ " to copy.")

                    else if facts.holdsOut then
                        Err ("The site goes in " ++ out ++ ", so " ++ from ++ " can't be copied into it.")

                    else if facts.inOut then
                        Err (from ++ " is inside " ++ out ++ ", which jorn build replaces.")

                    else if facts.folder then
                        List.foldl
                            (\file ->
                                Result.andThen
                                    (\( claimed, listed ) ->
                                        claim (to ++ file) (String.join "/" (folderName from :: file)) claimed
                                            |> Result.map
                                                (\again ->
                                                    ( again
                                                    , { to = to ++ file, kind = CopyStep { from = from, file = file }, scan = scannable (CopyStep { from = from, file = file }) (to ++ file) } :: listed
                                                    )
                                                )
                                    )
                            )
                            (Ok ( claims, steps ))
                            facts.files

                    else
                        let
                            target =
                                if folder then
                                    to ++ [ facts.name ]

                                else
                                    to
                        in
                        if List.isEmpty target then
                            Err ("The copy of " ++ from ++ " needs a file name, like \"/" ++ facts.name ++ "\".")

                        else
                            put target (CopyStep { from = from, file = [] }) from

                CompileFrom from ->
                    let
                        facts =
                            Dict.get from compiles |> Maybe.withDefault missing
                    in
                    if not facts.found then
                        Err ("There's no " ++ from ++ " to compile.")

                    else if facts.inOut then
                        Err (from ++ " is inside " ++ out ++ ", which jorn build replaces.")

                    else
                        put to (CompileStep from) from

                Text { path, text } ->
                    put to (TextStep text) ("the file " ++ path)

                Unknown value ->
                    Err ("The site has an asset jorn build doesn't know: " ++ Encode.encode 0 value)
    in
    List.foldl (\each -> Result.andThen (add each)) (Ok ( { files = Dict.empty, folders = Dict.empty }, [] )) found.assets
        |> Result.andThen
            (\( claims, steps ) ->
                claim [ "jorn.js" ] "Jorn's own jorn.js" claims
                    |> Result.map (\claimed -> ( claimed, { to = [ "jorn.js" ], kind = Patcher, scan = False } :: steps ))
            )
        |> Result.andThen
            (\( claims, steps ) ->
                List.foldl
                    (\page -> Result.andThen (\claimed -> claim page.to ("the page " ++ page.path) claimed))
                    (Ok claims)
                    found.pages
                    |> Result.map (\_ -> { steps = List.reverse steps, pages = List.map .to found.pages, base = found.base })
            )


{-| Whether a file can import from jorn.js: copied or written HTML, SVG and
scripts, and compiled TypeScript. Compiled Elm programs can't.
-}
scannable : StepKind -> List String -> Bool
scannable kind to =
    case kind of
        CopyStep _ ->
            canImport (String.join "/" to)

        TextStep _ ->
            canImport (String.join "/" to)

        CompileStep from ->
            typeScript from

        Patcher ->
            False


{-| Whether a source to compile is TypeScript, which `jorn build` compiles
by taking its types out, rather than an Elm program. A declaration file,
`.d.ts`, has only types, so it isn't one.
-}
typeScript : String -> Bool
typeScript from =
    let
        name =
            String.toLower from
    in
    (String.endsWith ".ts" name || String.endsWith ".mts" name)
        && not (String.endsWith ".d.ts" name || String.endsWith ".d.mts" name)


canImport : String -> Bool
canImport name =
    Regex.contains scriptOrPage name


scriptOrPage : Regex.Regex
scriptOrPage =
    Regex.fromStringWith { caseInsensitive = True, multiline = False } "\\.(html?|xhtml|svg|m?js)$"
        |> Maybe.withDefault Regex.never


{-| A folder as it was given, ready to have names put after it.
-}
folderName : String -> String
folderName from =
    let
        trimmed =
            if String.startsWith "./" from then
                String.dropLeft 2 from

            else
                from
    in
    if String.endsWith "/" trimmed && String.length trimmed > 1 then
        folderName (String.dropRight 1 trimmed)

    else
        trimmed


capitalize : String -> String
capitalize text =
    String.toUpper (String.left 1 text) ++ String.dropLeft 1 text



-- ENCODING


encodeSources : { copies : List String, compiles : List String } -> Value
encodeSources found =
    Encode.object
        [ ( "copies", Encode.list Encode.string found.copies )
        , ( "compiles", Encode.list Encode.string found.compiles )
        ]


encodePlan : Plan -> Value
encodePlan made =
    let
        count n what =
            String.fromInt n
                ++ " "
                ++ what
                ++ (if n == 1 then
                        ""

                    else
                        "s"
                   )
    in
    Encode.object
        [ ( "steps", Encode.list encodeStep made.steps )
        , ( "pages", Encode.list (Encode.list Encode.string) made.pages )
        , ( "base", Encode.string made.base )
        , ( "summary", Encode.string (count (List.length made.pages) "page" ++ " and " ++ count (List.length made.steps) "other file") )
        ]


encodeStep : Step -> Value
encodeStep step =
    Encode.object
        (( "to", Encode.list Encode.string step.to )
            :: ( "scan", Encode.bool step.scan )
            :: (case step.kind of
                    CopyStep { from, file } ->
                        [ ( "copy", Encode.string from ), ( "file", Encode.list Encode.string file ) ]

                    CompileStep from ->
                        ( "compile", Encode.string from )
                            :: (if typeScript from then
                                    [ ( "typescript", Encode.bool True ) ]

                                else
                                    []
                               )

                    TextStep text ->
                        [ ( "text", Encode.string text ) ]

                    Patcher ->
                        [ ( "patcher", Encode.bool True ) ]
               )
        )


encodeRendered : Rendered -> Value
encodeRendered found =
    Encode.object
        [ ( "pages", Encode.list (\page -> Encode.object [ ( "to", Encode.list Encode.string page.to ), ( "html", Encode.string page.html ) ]) found.pages )
        , ( "warnings", Encode.list Encode.string found.warnings )
        ]
