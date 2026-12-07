module CodecsTest exposing (suite)

import Cli.Codecs as Codecs exposing (Answer(..))
import Expect
import Test exposing (Test, describe, test)


app : String -> String -> Codecs.Source
app name text =
    { name = name, text = text, package = False }


{-| The generated Elm, or the problem, or the modules asked for.
-}
run : List String -> List Codecs.Source -> List String -> Result String Answer
run roots sources missing =
    Codecs.generate { roots = roots, migrations = Nothing, newVersion = False, sources = sources, missing = missing }


module_ : String -> Result String Answer -> Maybe String
module_ name result =
    case result of
        Ok (Generated files) ->
            List.filter (\( found, _ ) -> found == name) files.modules |> List.head |> Maybe.map Tuple.second

        _ ->
            Nothing


typescript : Result String Answer -> String
typescript result =
    case result of
        Ok (Generated files) ->
            files.typescript

        _ ->
            ""


contains : List String -> Maybe String -> Expect.Expectation
contains pieces text =
    case text of
        Nothing ->
            Expect.fail "no such module"

        Just found ->
            Expect.all (List.map (\piece -> \_ -> Expect.equal True (String.contains piece found) |> Expect.onFail ("missing: " ++ piece ++ "\n\n" ++ found)) pieces) ()


fails : String -> List String -> List Codecs.Source -> List String -> String -> Test
fails what roots sources missing piece =
    test what <|
        \_ ->
            case run roots sources missing of
                Err problem ->
                    Expect.equal True (String.contains piece problem) |> Expect.onFail problem

                Ok _ ->
                    Expect.fail "generated"


types : Codecs.Source
types =
    app "Types" """module Types exposing (Model, Color(..), Tree(..), Box)

import Dict exposing (Dict)


type alias Model =
    { count : Int, color : Color, tree : Tree, names : Dict String Int }


type Color
    = Red
    | Rgb Int Int Int


type Tree
    = Node (List Tree)


type alias Box a =
    { item : a }


type Internal
    = Internal
"""


suite : Test
suite =
    describe "jorn codecs"
        [ test "asks for a root module it hasn't been given" <|
            \_ -> run [ "Types.Model" ] [] [] |> Expect.equal (Ok (Need [ "Types.Model" ]))
        , test "then for the module of a type, once the root isn't a module" <|
            \_ -> run [ "Types.Model" ] [] [ "Types.Model" ] |> Expect.equal (Ok (Need [ "Types" ]))
        , test "and for the modules the types refer to" <|
            \_ ->
                run [ "Main" ] [ app "Main" "module Main exposing (Model)\n\nimport Types exposing (Color)\n\n\ntype alias Model =\n    { color : Color }\n" ] []
                    |> Expect.equal (Ok (Need [ "Types" ]))
        , test "a module stands for every type it exposes" <|
            \_ ->
                run [ "Types" ] [ types ] []
                    |> module_ "Codecs.Types"
                    |> contains
                        [ "module Codecs.Types exposing (boxDecoder, colorDecoder, encodeBox, encodeColor, encodeModel, encodeTree, modelDecoder, treeDecoder)"
                        , "encodeBox : (a -> Value) -> Types.Box a -> Value"
                        , "boxDecoder : Decoder a -> Decoder (Types.Box a)"
                        ]
        , test "records are objects, and custom types arrays starting with the constructor" <|
            \_ ->
                run [ "Types.Model" ] [ types ] [ "Types.Model" ]
                    |> module_ "Codecs.Types"
                    |> contains
                        [ "( \"count\", Encode.int value.count )"
                        , "( \"names\", Encode.dict identity Encode.int value.names )"
                        , "Types.Rgb a0 a1 a2 ->\n            Encode.list identity [ Encode.string \"Rgb\", Encode.int a0, Encode.int a1, Encode.int a2 ]"
                        , "Decode.succeed Types.Model\n        |> andMap (Decode.field \"count\" Decode.int)"
                        ]
        , test "a recursive type's decoder waits for itself" <|
            \_ ->
                run [ "Types.Tree" ] [ types ] [ "Types.Tree" ]
                    |> module_ "Codecs.Types"
                    |> contains [ "(Decode.list (Decode.lazy (\\_ -> treeDecoder)))" ]
        , test "the helpers it uses come along, and only those" <|
            \_ ->
                let
                    generated =
                        run [ "Types.Color" ] [ types ] [ "Types.Color" ] |> module_ "Codecs.Types"
                in
                Expect.all
                    [ \_ -> contains [ "andMap : Decoder a -> Decoder (a -> b) -> Decoder b" ] generated
                    , \_ -> Expect.equal (Just False) (Maybe.map (String.contains "floatToJson") generated)
                    , \_ -> Expect.equal (Just False) (Maybe.map (String.contains "import Dict") generated)
                    ]
                    ()
        , test "a Maybe of something that can be null is an array" <|
            \_ ->
                run [ "M.T" ] [ app "M" "module M exposing (T)\n\nimport Json.Encode\n\n\ntype alias T =\n    { a : Maybe Int, b : Maybe (Maybe Int), c : Maybe Json.Encode.Value }\n" ] [ "M.T" ]
                    |> Expect.all
                        [ module_ "Codecs.M" >> contains [ "maybeToJson Encode.int value.a", "maybeToArray (maybeToJson Encode.int) value.b", "maybeToArray identity value.c" ]
                        , typescript >> String.contains "export type T = { a: number | null; b: [] | [number | null]; c: [] | [unknown] };" >> Expect.equal True
                        ]
        , test "a type with a codec of its own module's uses it" <|
            \_ ->
                run [ "M.T" ]
                    [ app "M" "module M exposing (T)\n\nimport Secret exposing (Secret)\n\n\ntype alias T =\n    { secret : Secret }\n"
                    , app "Secret" "module Secret exposing (Secret, encodeSecret, secretDecoder)\n\n\ntype Secret\n    = Secret Int\n\n\nencodeSecret =\n    Debug.todo \"\"\n\n\nsecretDecoder =\n    Debug.todo \"\"\n"
                    ]
                    [ "M.T" ]
                    |> Expect.all
                        [ module_ "Codecs.M" >> contains [ "import Secret", "Secret.encodeSecret value.secret", "Secret.secretDecoder" ]
                        , module_ "Codecs.Secret" >> Expect.equal Nothing
                        , typescript >> String.contains "secret: unknown" >> Expect.equal True
                        ]
        , test "TypeScript gets a namespace for each module" <|
            \_ ->
                run [ "Types" ] [ types ] []
                    |> typescript
                    |> String.contains "export declare namespace Types {\n  export type Model = { count: number; color: Types.Color; tree: Types.Tree; names: Record<string, number> };\n  export type Color =\n    | [\"Red\"]\n    | [\"Rgb\", number, number, number];"
                    |> Expect.equal True
        , fails "a function names the field it's in"
            [ "M.T" ]
            [ app "M" "module M exposing (T)\n\n\ntype alias T =\n    { inner : { onSave : String -> Int } }\n" ]
            [ "M.T" ]
            "M.T → .inner → .onSave is a function, and functions can't be encoded."
        , fails "so does a command"
            [ "M.T" ]
            [ app "M" "module M exposing (T(..))\n\n\ntype T\n    = Saving (Cmd Int)\n" ]
            [ "M.T" ]
            "M.T → Saving → Platform.Cmd.Cmd is a command, which can't be encoded."
        , fails "a type whose constructors aren't exposed"
            [ "Types.Model" ]
            [ app "Types" (String.replace "Color(..)" "Color" types.text) ]
            [ "Types.Model" ]
            "Types.Model → .color → Types.Color: Types doesn't expose the constructors of Color. Expose them with Color(..), or have Types expose encodeColor and colorDecoder of its own."
        , fails "a type its module doesn't expose"
            [ "M.T" ]
            [ app "M" "module M exposing (T)\n\n\ntype alias T =\n    { hidden : Hidden }\n\n\ntype Hidden\n    = Hidden\n" ]
            [ "M.T" ]
            "M.T → .hidden → M.Hidden: M doesn't expose Hidden."
        , fails "an extensible record"
            [ "M.T" ]
            [ app "M" "module M exposing (T)\n\n\ntype alias T a =\n    { a | x : Int }\n" ]
            [ "M.T" ]
            "M.T is an extensible record"
        , fails "a module that isn't there"
            [ "M.T" ]
            [ app "M" "module M exposing (T)\n\nimport Gone\n\n\ntype alias T =\n    { x : Gone.Thing }\n" ]
            [ "M.T", "Gone" ]
            "M.T → .x → Gone.Thing: there's no module Gone"
        , fails "a root that isn't there" [ "M.T" ] [] [ "M.T", "M" ] "There's no module M.T, and no module M for a type T."
        , fails "no roots at all" [] [] [] "jorn codecs needs types to write codecs for"
        , fails "a module that doesn't parse" [ "M" ] [ app "M" "module M exposing (" ] [] "The module M doesn't parse."
        ]
