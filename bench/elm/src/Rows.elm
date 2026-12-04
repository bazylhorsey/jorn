module Rows exposing (Model, Msg(..), Row, init, update)

{-| The model and update both benchmark apps share, so they do the same work
and differ only in how they render: a table of rows, as in the usual
framework benchmarks, with labels from a fixed sequence so every run and
both apps see the same ones.
-}

import Array


type alias Row =
    { id : Int
    , label : String
    }


type alias Model =
    { rows : List Row
    , nextId : Int
    , seed : Int
    , selected : Int
    }


type Msg
    = Create Int
    | Append Int
    | UpdateEvery10th
    | Clear
    | SwapRows
    | Reverse
    | Select Int
    | Remove Int


init : Model
init =
    { rows = [], nextId = 1, seed = 42, selected = -1 }


update : Msg -> Model -> Model
update msg model =
    case msg of
        Create count ->
            let
                ( rows, next ) =
                    build count model
            in
            { next | rows = rows }

        Append count ->
            let
                ( rows, next ) =
                    build count model
            in
            { next | rows = model.rows ++ rows }

        UpdateEvery10th ->
            { model
                | rows =
                    List.indexedMap
                        (\index row ->
                            if modBy 10 index == 0 then
                                { row | label = row.label ++ " !!!" }

                            else
                                row
                        )
                        model.rows
            }

        Clear ->
            { model | rows = [] }

        SwapRows ->
            let
                rows =
                    Array.fromList model.rows
            in
            case ( Array.get 1 rows, Array.get 998 rows ) of
                ( Just second, Just last ) ->
                    { model | rows = Array.toList (Array.set 1 last (Array.set 998 second rows)) }

                _ ->
                    model

        Reverse ->
            { model | rows = List.reverse model.rows }

        Select id ->
            { model | selected = id }

        Remove id ->
            { model | rows = List.filter (\row -> row.id /= id) model.rows }


build : Int -> Model -> ( List Row, Model )
build count model =
    let
        ( rows, seed ) =
            List.foldl
                (\offset ( acc, s ) ->
                    let
                        ( label, nextSeed ) =
                            labelFrom s
                    in
                    ( { id = model.nextId + offset, label = label } :: acc, nextSeed )
                )
                ( [], model.seed )
                (List.range 0 (count - 1))
    in
    ( List.reverse rows, { model | nextId = model.nextId + count, seed = seed } )


labelFrom : Int -> ( String, Int )
labelFrom seed =
    let
        a =
            step seed

        b =
            step a

        c =
            step b
    in
    ( pick adjectives a ++ " " ++ pick colours b ++ " " ++ pick nouns c, c )


{-| The minimal standard generator, which stays within the integers a
JavaScript number holds exactly.
-}
step : Int -> Int
step seed =
    modBy 2147483647 (seed * 16807)


pick : Array.Array String -> Int -> String
pick words seed =
    Array.get (modBy (Array.length words) (seed // 65536)) words |> Maybe.withDefault ""


adjectives : Array.Array String
adjectives =
    Array.fromList [ "pretty", "large", "big", "small", "tall", "short", "long", "handsome", "plain", "quaint", "clean", "elegant", "easy", "angry", "crazy", "helpful", "mushy", "odd", "unsightly", "adorable", "important", "inexpensive", "cheap", "expensive", "fancy" ]


colours : Array.Array String
colours =
    Array.fromList [ "red", "yellow", "blue", "green", "pink", "brown", "purple", "brown", "white", "black", "orange" ]


nouns : Array.Array String
nouns =
    Array.fromList [ "table", "chair", "house", "bbq", "desk", "car", "pony", "cookie", "sandwich", "burger", "pizza", "mouse", "keyboard" ]
