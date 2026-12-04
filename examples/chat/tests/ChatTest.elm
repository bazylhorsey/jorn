module ChatTest exposing (suite)

{-| What one page of the chat shows and does, checked on its model and view
with `Jorn.Dev.Simulate`. server/test/chat.mjs runs pages on a real server,
for what only sockets and the server's ports can show.
-}

import Expect
import Jorn.Dev.Query as Query exposing (Query)
import Jorn.Dev.Simulate as Simulate
import Jorn.Element exposing (Element)
import Json.Encode as Encode exposing (Value)
import Main
import Test exposing (Test, describe, test)


suite : Test
suite =
    describe "The chat example"
        [ test "starts with the name and recent lines the server sends" <|
            \_ ->
                joining "Ada" [ said "Bob" "Hi", joined "Cy" ]
                    |> Expect.all
                        [ Simulate.view >> Query.has (Query.and (Query.id "me") (Query.text "You're Ada")) >> Expect.equal True
                        , lines >> Expect.equal [ "Bob Hi", "Cy joined" ]
                        ]
        , test "is a guest when the flags don't say who" <|
            \_ ->
                Simulate.application { init = Main.init, update = Main.update, view = Main.view }
                    |> Simulate.start Encode.null
                    |> Expect.all
                        [ Simulate.view >> Query.has (Query.text "You're Guest") >> Expect.equal True
                        , lines >> Expect.equal []
                        ]
        , test "shows what it hears, in order, with comings and goings as notes" <|
            \_ ->
                joining "Ada" []
                    |> Simulate.message (Main.Heard (joined "Bob"))
                    |> Simulate.message (Main.Heard (said "Bob" "Hello"))
                    |> Simulate.message (Main.Heard (left "Bob"))
                    |> Expect.all
                        [ lines >> Expect.equal [ "Bob joined", "Bob Hello", "Bob left" ]
                        , Simulate.view >> Query.findAll (Query.element (Query.class "note")) >> List.map textOf >> Expect.equal [ "Bob joined", "Bob left" ]
                        ]
        , test "skips a line it can't read" <|
            \_ ->
                joining "Ada" []
                    |> Simulate.message (Main.Heard (Encode.object [ ( "text", Encode.string "Who said this?" ) ]))
                    |> lines
                    |> Expect.equal []
        , test "keeps the last hundred lines" <|
            \_ ->
                List.foldl (\n -> Simulate.message (Main.Heard (said "Bob" (String.fromInt n)))) (joining "Ada" []) (List.range 1 105)
                    |> lines
                    |> Expect.all
                        [ List.length >> Expect.equal 100
                        , List.head >> Expect.equal (Just "Bob 6")
                        , List.reverse >> List.head >> Expect.equal (Just "Bob 105")
                        ]
        , test "sending clears the field, and the line waits to come back from the server" <|
            \_ ->
                joining "Ada" []
                    |> Simulate.input draft "  Hello  "
                    |> Simulate.submit form []
                    |> Expect.all
                        [ Simulate.view >> Query.has (Query.and (Query.id "draft") (Query.attribute "value" "")) >> Expect.equal True
                        , lines >> Expect.equal []
                        ]
        , test "a blank message isn't sent" <|
            \_ ->
                joining "Ada" []
                    |> Simulate.input draft "   "
                    |> Simulate.submit form []
                    |> Simulate.view
                    |> Query.has (Query.and (Query.id "draft") (Query.attribute "value" "   "))
                    |> Expect.equal True
        ]


joining : String -> List Value -> Simulate.Simulation Main.Model Main.Msg
joining name recent =
    Simulate.application { init = Main.init, update = Main.update, view = Main.view }
        |> Simulate.start (Encode.object [ ( "name", Encode.string name ), ( "recent", Encode.list identity recent ) ])


said : String -> String -> Value
said name text =
    Encode.object [ ( "name", Encode.string name ), ( "text", Encode.string text ) ]


joined : String -> Value
joined name =
    Encode.object [ ( "name", Encode.string name ), ( "joined", Encode.bool True ) ]


left : String -> Value
left name =
    Encode.object [ ( "name", Encode.string name ), ( "left", Encode.bool True ) ]


lines : Simulate.Simulation model msg -> List String
lines simulation =
    Query.findAll (Query.child (Query.tag "li") (Query.element (Query.id "lines"))) (Simulate.view simulation)
        |> List.map textOf


draft : Query
draft =
    Query.element (Query.id "draft")


form : Query
form =
    Query.element (Query.tag "form")


{-| The text in an element, from its HTML.
-}
textOf : Element msg -> String
textOf element =
    Jorn.Element.toString element
        |> String.split "<"
        |> List.map (String.split ">" >> List.drop 1 >> String.concat)
        |> String.concat
