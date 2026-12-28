port module Main exposing (main)

{-| The `jorn` command's logic, which TypeScript asks for in cli/worker.ts:
each request starts this worker with the request as its flags, and the
answer comes back through `answer`. What's left in TypeScript is what needs
a computer: files, processes, hashing and the network.
-}

import Cli.Codecs as Codecs
import Cli.Command as Command
import Cli.Dev as Dev
import Cli.Plan as Plan
import Cli.Stamp as Stamp
import Cli.Trim as Trim
import Dict
import Json.Decode as Decode exposing (Decoder)
import Json.Encode as Encode exposing (Value)


port answer : Value -> Cmd msg


main : Program Value () ()
main =
    Platform.worker
        { init = \request -> ( (), answer (respond request) )
        , update = \_ model -> ( model, Cmd.none )
        , subscriptions = \_ -> Sub.none
        }


respond : Value -> Value
respond request =
    case Decode.decodeValue (Decode.field "ask" Decode.string |> Decode.andThen asked) request of
        Ok (Ok value) ->
            value

        Ok (Err problem) ->
            Encode.object [ ( "error", Encode.string problem ) ]

        Err problem ->
            Encode.object [ ( "error", Encode.string ("Jorn's command got a request it doesn't know: " ++ Decode.errorToString problem) ) ]


asked : String -> Decoder (Result String Value)
asked name =
    case name of
        "command" ->
            Decode.map2 (\args packageJson -> Command.command args packageJson |> Result.map Command.encode)
                (Decode.field "args" (Decode.list Decode.string))
                (Decode.field "packageJson" (Decode.nullable Decode.string))

        "sources" ->
            Decode.map2 (\site message -> Plan.description site message |> Result.map (Plan.sources >> Plan.encodeSources))
                (Decode.field "site" Decode.string)
                (Decode.field "message" Decode.value)

        "plan" ->
            Decode.map5
                (\site out message copies compiles ->
                    Plan.description site message
                        |> Result.andThen (Plan.plan out (Dict.fromList copies) (Dict.fromList compiles))
                        |> Result.map Plan.encodePlan
                )
                (Decode.field "site" Decode.string)
                (Decode.field "out" Decode.string)
                (Decode.field "message" Decode.value)
                (Decode.field "copies" (Decode.keyValuePairs facts))
                (Decode.field "compiles" (Decode.keyValuePairs facts))

        "pages" ->
            Decode.map2 (\site message -> Plan.rendered site message |> Result.map Plan.encodeRendered)
                (Decode.field "site" Decode.string)
                (Decode.field "message" Decode.value)

        "trim" ->
            Decode.map2
                (\patcher files ->
                    let
                        trimmed =
                            Trim.trim patcher files
                    in
                    Ok (Encode.object [ ( "text", Encode.string trimmed.text ), ( "note", Encode.string trimmed.note ) ])
                )
                (Decode.field "patcher" Decode.string)
                (Decode.field "files" (Decode.list file))

        "stamp" ->
            Decode.map3
                (\base hashes text ->
                    let
                        stamped =
                            Stamp.stamp base (Dict.fromList hashes) text
                    in
                    Ok (Encode.object [ ( "text", Encode.string stamped.text ), ( "missing", Encode.list Encode.string stamped.missing ) ])
                )
                (Decode.field "base" Decode.string)
                (Decode.field "hashes" (Decode.keyValuePairs Decode.string))
                (Decode.field "text" Decode.string)

        "codecs" ->
            Decode.map5
                (\roots migrations newVersion files missing ->
                    Codecs.generate { roots = roots, migrations = migrations, newVersion = newVersion, sources = files, missing = missing }
                        |> Result.map Codecs.encodeAnswer
                )
                (Decode.field "roots" (Decode.list Decode.string))
                (Decode.maybe (Decode.field "migrations" Decode.string))
                (Decode.oneOf [ Decode.field "newVersion" Decode.bool, Decode.succeed False ])
                (Decode.field "files"
                    (Decode.list
                        (Decode.map3 Codecs.Source
                            (Decode.field "name" Decode.string)
                            (Decode.field "text" Decode.string)
                            (Decode.field "package" Decode.bool)
                        )
                    )
                )
                (Decode.field "missing" (Decode.list Decode.string))

        "dev" ->
            Decode.map (Dev.proxies >> Result.map Dev.encode)
                (Decode.field "proxy" (Decode.keyValuePairs Decode.string))

        _ ->
            Decode.fail ("no such request: " ++ name)


facts : Decoder Plan.Facts
facts =
    Decode.map6 Plan.Facts
        (Decode.field "found" Decode.bool)
        (Decode.field "folder" Decode.bool)
        (Decode.field "name" Decode.string)
        (Decode.field "files" (Decode.list (Decode.list Decode.string)))
        (Decode.field "holdsOut" Decode.bool)
        (Decode.field "inOut" Decode.bool)


{-| A file that can import from jorn.js: a page, or HTML or a script the
site copies or writes. Which it is goes by its name.
-}
file : Decoder Trim.File
file =
    Decode.map2 (\to text -> { name = String.join "/" to, html = isPage (String.join "/" to), text = text })
        (Decode.field "to" (Decode.list Decode.string))
        (Decode.field "text" Decode.string)


isPage : String -> Bool
isPage name =
    List.any (\ending -> String.endsWith ending (String.toLower name)) [ ".html", ".htm", ".xhtml", ".svg" ]
