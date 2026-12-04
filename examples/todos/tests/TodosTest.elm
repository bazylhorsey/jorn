module TodosTest exposing (suite)

{-| What the todos app does, checked on its model and view with
`Jorn.Dev.Simulate`, without a browser. client/test/example.mjs runs the same
app in a page, for what only a DOM can show.
-}

import Expect
import Jorn.Dev.Query as Query exposing (Query)
import Jorn.Dev.Simulate as Simulate
import Jorn.Element exposing (Element)
import Json.Encode as Encode
import Main
import Test exposing (Test, describe, test)


suite : Test
suite =
    describe "The todos example"
        [ test "starts from the saved list" <|
            \_ ->
                started
                    |> titles
                    |> Expect.equal [ "Read the docs" ]
        , test "progress counts what's done" <|
            \_ ->
                started
                    |> Simulate.view
                    |> Query.has (Query.and (Query.attribute "role" "progressbar") (Query.aria "valuenow" "1"))
                    |> Expect.equal True
        , test "adds todos, trimmed, and clears the field" <|
            \_ ->
                started
                    |> add "Write an example"
                    |> add "  Ship v1  "
                    |> Expect.all
                        [ titles >> Expect.equal [ "Read the docs", "Write an example", "Ship v1" ]
                        , Simulate.view >> Query.has (Query.and (Query.aria "label" "New todo") (Query.attribute "value" "")) >> Expect.equal True
                        ]
        , test "ignores an empty todo" <|
            \_ ->
                started
                    |> add "   "
                    |> titles
                    |> Expect.equal [ "Read the docs" ]
        , test "ticking marks the item done and counts what's left" <|
            \_ ->
                started
                    |> add "Write an example"
                    |> Simulate.event (checkbox "Write an example") "change" [ ( "target", Encode.object [ ( "checked", Encode.bool True ) ] ) ]
                    |> Simulate.view
                    |> Expect.all
                        [ Query.has (Query.text "0 left") >> Expect.equal True
                        , Query.findAll (Query.element (Query.and (Query.tag "li") (Query.class "done"))) >> List.length >> Expect.equal 2
                        ]
        , test "filters" <|
            \_ ->
                started
                    |> add "Write an example"
                    |> Simulate.click (button "Active")
                    |> Expect.all
                        [ titles >> Expect.equal [ "Write an example" ]
                        , Simulate.view >> Query.has (Query.and (Query.text "Active") (Query.aria "pressed" "true")) >> Expect.equal True
                        , Simulate.click (button "Completed") >> titles >> Expect.equal [ "Read the docs" ]
                        , Simulate.click (button "All") >> titles >> Expect.equal [ "Read the docs", "Write an example" ]
                        ]
        , test "Enter saves an edit" <|
            \_ ->
                started
                    |> Simulate.click (label "Edit Read the docs")
                    |> Simulate.input editor "Read the whole docs"
                    |> Simulate.submit (Query.child (Query.tag "form") (Query.element (Query.tag "li"))) []
                    |> titles
                    |> Expect.equal [ "Read the whole docs" ]
        , test "Escape keeps the old title" <|
            \_ ->
                started
                    |> Simulate.click (label "Edit Read the docs")
                    |> Simulate.input editor "Something else"
                    |> Simulate.event editor "keydown" [ ( "key", Encode.string "Escape" ) ]
                    |> Expect.all
                        [ titles >> Expect.equal [ "Read the docs" ]
                        , Simulate.view >> Query.find editor >> Expect.equal Nothing
                        ]
        , test "an edit to nothing deletes the todo" <|
            \_ ->
                started
                    |> Simulate.click (label "Edit Read the docs")
                    |> Simulate.input editor " "
                    |> Simulate.event editor "blur" []
                    |> titles
                    |> Expect.equal []
        , test "deletes one, then clears what's completed" <|
            \_ ->
                started
                    |> add "Write an example"
                    |> add "Ship v1"
                    |> Simulate.click (label "Delete Write an example")
                    |> Expect.all
                        [ titles >> Expect.equal [ "Read the docs", "Ship v1" ]
                        , Simulate.click (button "Clear completed")
                            >> Expect.all
                                [ titles >> Expect.equal [ "Ship v1" ]
                                , Simulate.view >> Query.find (button "Clear completed") >> Expect.equal Nothing
                                ]
                        ]
        , test "the footer goes when the list is empty" <|
            \_ ->
                started
                    |> Simulate.click (label "Delete Read the docs")
                    |> Simulate.view
                    |> Query.find (Query.element (Query.tag "footer"))
                    |> Expect.equal Nothing
        , test "every step reached a handler" <|
            \_ ->
                started
                    |> add "Write an example"
                    |> Simulate.click (button "Active")
                    |> Simulate.click (label "Delete Write an example")
                    |> Simulate.history
                    |> List.filter isProblem
                    |> Expect.equal []
        ]


started : Simulate.Simulation Main.Model Main.Msg
started =
    Simulate.application { init = Main.init, update = Main.update, view = Main.view }
        |> Simulate.start (Encode.list identity [ Encode.object [ ( "id", Encode.int 1 ), ( "title", Encode.string "Read the docs" ), ( "done", Encode.bool True ) ] ])


add : String -> Simulate.Simulation model msg -> Simulate.Simulation model msg
add title =
    Simulate.input draft title
        >> Simulate.submit (Query.child (Query.tag "form") (Query.element (Query.tag "main"))) []


titles : Simulate.Simulation model msg -> List String
titles simulation =
    Query.findAll (Query.descendant (Query.tag "label") (Query.element (Query.tag "li"))) (Simulate.view simulation)
        |> List.map textOf


{-| The text in an element, from its HTML.
-}
textOf : Element msg -> String
textOf element =
    Jorn.Element.toString element
        |> String.split "<"
        |> List.map (String.split ">" >> List.drop 1 >> String.concat)
        |> String.concat


draft : Query
draft =
    Query.element (Query.aria "label" "New todo")


editor : Query
editor =
    Query.element (Query.aria "label" "Title")


checkbox : String -> Query
checkbox title =
    Query.descendant (Query.attribute "type" "checkbox") (Query.element (Query.and (Query.tag "label") (Query.text title)))


button : String -> Query
button name =
    Query.element (Query.and (Query.tag "button") (Query.text name))


label : String -> Query
label name =
    Query.element (Query.aria "label" name)


isProblem : Simulate.Event msg -> Bool
isProblem event =
    case event of
        Simulate.Problem _ ->
            True

        _ ->
            False
