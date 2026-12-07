module MigrationsTest exposing (suite)

import Cli.Codecs as Codecs exposing (Answer(..))
import Cli.Migrations as Migrations
import Expect
import Test exposing (Test, describe, test)


app : String -> String -> Codecs.Source
app name text =
    { name = name, text = text, package = False }


{-| What jorn codecs answers for the model `Types.Model`, given these
modules, and whether to save a new version.
-}
run : Bool -> List Codecs.Source -> Result String Answer
run newVersion sources =
    Codecs.generate { roots = [], migrations = Just "Types.Model", newVersion = newVersion, sources = sources, missing = [] }


versions : Result String Answer -> Maybe Codecs.Versions
versions result =
    case result of
        Ok (Generated files) ->
            files.versions

        _ ->
            Nothing


{-| A file the answer has: a generated module, or one for migrations/.
-}
file : String -> Result String Answer -> Maybe String
file name result =
    case result of
        Ok (Generated files) ->
            List.filter (\( found, _ ) -> found == name) (files.modules ++ (Maybe.map .written files.versions |> Maybe.withDefault []))
                |> List.head
                |> Maybe.map Tuple.second

        _ ->
            Nothing


contains : List String -> Maybe String -> Expect.Expectation
contains pieces text =
    case text of
        Nothing ->
            Expect.fail "no such file"

        Just found ->
            Expect.all (List.map (\piece -> \_ -> Expect.equal True (String.contains piece found) |> Expect.onFail ("missing: " ++ piece ++ "\n\n" ++ found)) pieces) ()


fails : String -> Result String Answer -> String -> Test
fails what result piece =
    test what <|
        \_ ->
            case result of
                Err problem ->
                    Expect.equal True (String.contains piece problem) |> Expect.onFail problem

                Ok _ ->
                    Expect.fail "generated"


types : String -> Codecs.Source
types body =
    app "Types" ("module Types exposing (..)\n\nimport Array exposing (Array)\nimport Dict exposing (Dict)\n\n\n" ++ body)


first : String
first =
    """type alias Model =
    { count : Int
    , color : Color
    , shape : Shape Float
    , point : Point
    , items : Array (Maybe Color)
    , byName : Dict String Color
    , pair : ( Color, Int )
    , outcome : Result String Color
    , status : Status
    }


type Color
    = Red
    | Green


type Shape a
    = Circle a
    | Many (List (Shape a))


type alias Point =
    { x : Int, y : Int }


type Status
    = Active
    | Away String
"""


second : String
second =
    """type alias Model =
    { count : String
    , color : Color
    , shape : Shape Float
    , spot : Spot
    , items : Array (Maybe Color)
    , byName : Dict String Color
    , pair : ( Color, Int )
    , outcome : Result String Color
    , status : Status
    , note : String
    }


type Color
    = Red
    | Green
    | Blue


type Shape b
    = Circle b
    | Many (List (Shape b))
    | Square b


type alias Spot =
    { x : Int, y : Int }


type Status
    = Active
"""


{-| Version 1 of `first`, as jorn codecs saves it.
-}
savedFirst : List Codecs.Source
savedFirst =
    case run True [ types first ] of
        Ok (Generated files) ->
            List.map (\( name, text ) -> app name text) (Maybe.map .written files.versions |> Maybe.withDefault [])

        _ ->
            []


withId : Codecs.Source
withId =
    app "Types" "module Types exposing (Id, Model, encodeId, idDecoder)\n\nimport Json.Decode\nimport Json.Encode\n\n\ntype alias Model =\n    { id : Id, ids : List Id }\n\n\ntype Id\n    = Id Int\n\n\nencodeId : Id -> Json.Encode.Value\nencodeId (Id id) =\n    Json.Encode.int id\n\n\nidDecoder : Json.Decode.Decoder Id\nidDecoder =\n    Json.Decode.map Id Json.Decode.int\n"


suite : Test
suite =
    describe "jorn codecs --migrations"
        [ test "names versions V1.Types, V2.Types and so on" <|
            \_ ->
                List.map Migrations.frozenVersion [ "V2.Types", "V10.Page.Home", "V0.Types", "V02.Types", "V2", "Types", "Vx.Types" ]
                    |> Expect.equal [ Just ( 2, "Types" ), Just ( 10, "Page.Home" ), Nothing, Nothing, Nothing, Nothing, Nothing ]
        , test "until there's a version, the model is saved as version 1, which isn't in migrations/ yet" <|
            \_ ->
                run False [ types first ]
                    |> versions
                    |> Maybe.map (\found -> ( found.version, found.newest, List.map Tuple.first found.written ))
                    |> Expect.equal (Just ( 1, Nothing, [] ))
        , test "and Codecs.Migrations reads only that, or a model saved without a version" <|
            \_ ->
                run False [ types first ]
                    |> file "Codecs.Migrations"
                    |> contains
                        [ "module Codecs.Migrations exposing (decoder, encode, version)"
                        , "encode : Types.Model -> Value"
                        , "Just 1 ->\n                        Decode.field \"model\" Codecs.Types.modelDecoder"
                        , "Nothing ->\n                        Codecs.Types.modelDecoder"
                        ]
        , test "a new version is a copy of the app's types the model reaches" <|
            \_ ->
                run True [ types first ]
                    |> file "V1.Types"
                    |> contains
                        [ "module V1.Types exposing (..)"
                        , "import Array\nimport Dict\n\n\ntype alias Model =\n    { count : Int\n    , color : Color\n    , shape : Shape Float"
                        , "    , items : Array.Array (Maybe Color)\n    , byName : Dict.Dict String Color\n"
                        , "type Shape a\n    = Circle a\n    | Many (List (Shape a))"
                        , "type alias Point =\n    { x : Int\n    , y : Int\n    }"
                        ]
        , test "with codecs, and none in the TypeScript" <|
            \_ ->
                case run True [ types first ] of
                    Ok (Generated files) ->
                        Expect.equal ( List.member "Codecs.V1.Types" (List.map Tuple.first files.modules), String.contains "V1" files.typescript ) ( True, False )

                    _ ->
                        Expect.fail "not generated"
        , test "a model that hasn't changed has no new version" <|
            \_ ->
                run True (types first :: savedFirst)
                    |> versions
                    |> Maybe.map (\found -> ( found.version, found.saved, found.written ))
                    |> Expect.equal (Just ( 1, Nothing, [] ))
        , test "and field order and type variables' names don't count as changes" <|
            \_ ->
                run True (types (String.replace "Shape a" "Shape z" first |> String.replace "Circle a" "Circle z" |> String.replace "    { count : Int\n    , color : Color\n" "    { color : Color\n    , count : Int\n") :: savedFirst)
                    |> versions
                    |> Maybe.map .saved
                    |> Expect.equal (Just Nothing)
        , test "one that has is the next version, once asked" <|
            \_ ->
                ( run False (types second :: savedFirst) |> versions |> Maybe.map (\found -> ( found.version, found.saved ))
                , run True (types second :: savedFirst) |> versions |> Maybe.map (\found -> ( found.version, found.saved, List.map Tuple.first found.written ))
                )
                    |> Expect.equal
                        ( Just ( 2, Nothing )
                        , Just ( 2, Just 2, [ "V2.Types", "V1ToV2" ] )
                        )
        , test "with a migration that converts what it can, and leaves a Debug.todo for the rest" <|
            \_ ->
                run True (types second :: savedFirst)
                    |> file "V1ToV2"
                    |> contains
                        [ "module V1ToV2 exposing (migrate)"
                        , "import Array\nimport Dict\nimport V1.Types\nimport V2.Types\n"
                        , "migrate : V1.Types.Model -> V2.Types.Model\nmigrate old =\n    { count = Debug.todo \"Types.Model.count was Int, is String now\"\n"
                        , "    , color = migrateColor old.color\n"
                        , "    , shape = migrateShape identity old.shape\n"
                        , "    , spot = Debug.todo \"Types.Model.spot is new: give it a value\"\n"
                        , "    , items = Array.map (Maybe.map migrateColor) old.items\n"
                        , "    , byName = Dict.map (\\_ v1 -> migrateColor v1) old.byName\n"
                        , "    , pair = Tuple.mapFirst migrateColor old.pair\n"
                        , "    , outcome = Result.map migrateColor old.outcome\n"
                        , "    , note = Debug.todo \"Types.Model.note is new: give it a value\"\n    }"
                        , "migrateShape : (a -> bNew) -> V1.Types.Shape a -> V2.Types.Shape bNew\nmigrateShape migrate_a old =\n    case old of\n        V1.Types.Circle a0 ->\n            V2.Types.Circle (migrate_a a0)\n\n        V1.Types.Many a0 ->\n            V2.Types.Many (List.map (migrateShape migrate_a) a0)"
                        , "        V1.Types.Away _ ->\n            Debug.todo \"Types.Status.Away is gone: pick what it becomes\""
                        ]
        , test "and counts them" <|
            \_ ->
                run True (types second :: savedFirst)
                    |> versions
                    |> Maybe.map .todos
                    |> Expect.equal (Just [ ( "V1ToV2", 4 ) ])
        , test "Codecs.Migrations reads each version through the migrations after it" <|
            \_ ->
                run True (types second :: savedFirst)
                    |> file "Codecs.Migrations"
                    |> contains
                        [ "import V1ToV2\nimport V2.Types\n"
                        , "Just 2 ->\n                        Decode.field \"model\" Codecs.Types.modelDecoder"
                        , "Just 1 ->\n                        Decode.field \"model\" fromVersion1"
                        , "Saved by version \" ++ String.fromInt other ++ \" of Types.Model, and this code reads versions 1 to 2."
                        , "Nothing ->\n                        fromVersion1"
                        , "fromVersion1 : Decoder Types.Model\nfromVersion1 =\n    Codecs.V1.Types.modelDecoder\n        |> Decode.map V1ToV2.migrate\n        |> Decode.andThen asCurrent"
                        , "asCurrent : V2.Types.Model -> Decoder Types.Model"
                        ]
        , test "a migration that's there already stays as it is" <|
            \_ ->
                run True (types second :: app "V1ToV2" "module V1ToV2 exposing (migrate)\n\nmigrate = Debug.todo \"mine\"\n" :: savedFirst)
                    |> versions
                    |> Maybe.map (\found -> ( List.map Tuple.first found.written, found.todos ))
                    |> Expect.equal (Just ( [ "V2.Types" ], [ ( "V1ToV2", 1 ) ] ))
        , test "Debug.todo counts however Debug is imported, and not in comments or strings" <|
            \_ ->
                List.map Migrations.countTodos
                    [ "module A exposing (a)\n\n{-| Debug.todo -}\na = Debug.todo \"Debug.todo\"\n"
                    , "module A exposing (a)\n\nimport Debug as D\n\na = ( D.todo \"x\", [ D.todo \"y\" ] )\n"
                    , "module A exposing (a)\n\nimport Debug exposing (todo)\n\n\na =\n    let\n        b =\n            todo \"x\"\n    in\n    case b of\n        _ ->\n            \\c -> { c | d = todo \"y\" }\n"
                    , "module A exposing (a)\n\na = 1\n"
                    , "module A exposing ("
                    ]
                    |> Expect.equal [ Just 1, Just 2, Just 2, Just 0, Nothing ]
        , test "a type with codecs of its own isn't copied, and stays as it is" <|
            \_ ->
                run True [ withId ]
                    |> file "V1.Types"
                    |> contains [ "import Types\n\n\ntype alias Model =\n    { id : Types.Id\n    , ids : List Types.Id\n    }" ]
        , test "so it isn't a change" <|
            \_ ->
                run True (withId :: (Maybe.map (\text -> [ app "V1.Types" text ]) (file "V1.Types" (run True [ withId ])) |> Maybe.withDefault []))
                    |> versions
                    |> Maybe.map (\found -> ( found.version, found.saved ))
                    |> Expect.equal (Just ( 1, Nothing ))
        , fails "every version needs a migration to the next"
            (run False (types second :: savedFirst ++ [ app "V2.Types" (Maybe.withDefault "" (file "V2.Types" (run True (types second :: savedFirst)))) ]))
            "There's no migration V1ToV2 in migrations/, to turn a model saved by one version of Types.Model into the next. Write one with migrate : V1.Types.Model -> V2.Types.Model"
        , fails "the model is a type" (Codecs.generate { roots = [], migrations = Just "Types", newVersion = False, sources = [], missing = [] }) "jorn codecs keeps versions of a type, like Types.Model, and Types isn't one."
        , fails "that takes no type variables" (run False [ types (String.replace "type alias Model =" "type alias Model a =" first) ]) "Types.Model takes type variables"
        , fails "and has no codecs of its own"
            (run False [ app "Types" "module Types exposing (Model, encodeModel, modelDecoder)\n\n\ntype Model\n    = Model\n\n\nencodeModel =\n    1\n\n\nmodelDecoder =\n    1\n" ])
            "Types.Model has an encoder and a decoder of its own"
        ]
