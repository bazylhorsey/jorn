module QueryTest exposing (suite)

import Expect
import Jorn.Attribute as Attribute
import Jorn.Dev.Query as Query
import Jorn.Element as Element exposing (Element)
import Jorn.Element.Html as Html
import Jorn.Element.Keyed as Keyed
import Jorn.Element.Svg as Svg
import Jorn.Event as Event
import Jorn.Internal.Event as Routing
import Json.Encode as Encode
import Test exposing (Test, describe, test)


page : Element String
page =
    Html.div [ Attribute.id "page", Attribute.class "page page--paper" ]
        [ Html.header [ Attribute.class "top" ]
            [ Html.a [ Attribute.href "/" ] [ Element.text "Home" ]
            , Html.nav []
                [ Html.a [ Attribute.href "#work" ] [ Element.text "work" ]
                , Html.a [ Attribute.href "#contact", Attribute.attribute "aria-current" "true" ] [ Element.text "contact" ]
                ]
            ]
        , Html.main_ []
            [ Html.p [] [ Element.text "Hello, ", Html.strong [] [ Element.text "Joe" ], Element.text "!" ]
            , Html.div [] [ Element.text "Block ", Html.p [] [ Element.text "inside" ] ]
            , Html.ul [ Attribute.class "filters" ]
                [ Html.li [] [ Html.button [ Attribute.class "filter is-on", Event.onClick "all" ] [ Element.text "all" ] ]
                , Html.li [] [ Html.button [ Attribute.class "filter", Event.onClick "tools" ] [ Element.text "tools" ] ]
                ]
            , Element.fragment
                [ Html.span [ Attribute.attribute "data-test-id" "spliced" ] [ Element.text "from a fragment" ]
                , Element.memo [ Encode.int 1 ] (\() -> Html.em [ Attribute.style "color" "red" ] [ Element.text "memo" ])
                ]
            , Keyed.ul [] [ ( "a", Html.li [ Attribute.id "keyed" ] [ Element.text "keyed" ] ) ]
            , Svg.svg [] [ Svg.circle [ Attribute.attribute "r" "4" ] [] ]
            , Html.input [ Attribute.attribute "disabled" "", Attribute.name "email" ]
            , Html.span [ Attribute.style "display" "inline-block" ] [ Element.text "a", Html.div [ Attribute.style "display" "inline" ] [ Element.text "b" ] ]
            ]
        ]


texts : List (Element msg) -> List String
texts =
    List.map Element.toString


suite : Test
suite =
    describe "Jorn.Dev.Query"
        [ describe "selectors"
            [ test "tag" <|
                \_ ->
                    Query.findAll (Query.element (Query.tag "a")) page
                        |> List.length
                        |> Expect.equal 3
            , test "the root itself" <|
                \_ ->
                    Query.findPath (Query.element (Query.id "page")) page
                        |> Expect.equal (Just [])
            , test "class, as one of several, and several at once in any order" <|
                \_ ->
                    ( Query.has (Query.class "page--paper") page
                    , Query.has (Query.class "is-on filter") page
                    , Query.has (Query.class "is") page
                    )
                        |> Expect.equal ( True, True, False )
            , test "attribute, with a value or just present" <|
                \_ ->
                    ( Query.findAll (Query.element (Query.attribute "href" "#work")) page |> List.length
                    , Query.findAll (Query.element (Query.attribute "href" "")) page |> List.length
                    , Query.has (Query.attribute "disabled" "") page
                    )
                        |> Expect.equal ( 1, 3, True )
            , test "data, testId and aria" <|
                \_ ->
                    ( Query.has (Query.testId "spliced") page
                    , Query.has (Query.data "test-id" "spliced") page
                    , Query.find (Query.element (Query.aria "current" "true")) page |> Maybe.map Element.toString
                    )
                        |> Expect.equal ( True, True, Just "<a aria-current=\"true\" href=\"#contact\">contact</a>" )
            , test "style, with a value or any value" <|
                \_ ->
                    ( Query.has (Query.style "color" "red") page
                    , Query.has (Query.style "color" "") page
                    , Query.has (Query.style "color" "blue") page
                    )
                        |> Expect.equal ( True, True, False )
            , test "namespaced" <|
                \_ ->
                    ( Query.has (Query.namespaced Svg.namespace "circle") page
                    , Query.has (Query.tag "circle") page
                    )
                        |> Expect.equal ( True, False )
            , test "and" <|
                \_ ->
                    Query.findAll (Query.element (Query.tag "button" |> Query.and (Query.class "is-on"))) page
                        |> texts
                        |> Expect.equal [ "<button class=\"filter is-on\">all</button>" ]
            , test "text includes inline children but not blocks" <|
                \_ ->
                    ( Query.has (Query.text "Hello, Joe!") page
                    , Query.has (Query.text "Block ") page
                    , Query.has (Query.text "Block inside") page
                    )
                        |> Expect.equal ( True, True, False )
            , test "text counts elements styled inline" <|
                \_ ->
                    Query.has (Query.text "ab") page
                        |> Expect.equal True
            , test "text has to match exactly" <|
                \_ ->
                    Query.has (Query.text "Hello") page
                        |> Expect.equal False
            , test "a br is a line break in text" <|
                \_ ->
                    Html.p [] [ Element.text "one", Html.br [], Element.text "two" ]
                        |> Query.matches (Query.text "one\ntwo")
                        |> Expect.equal True
            , test "matches looks at the element only" <|
                \_ ->
                    ( Query.matches (Query.id "page") page
                    , Query.matches (Query.tag "button") page
                    )
                        |> Expect.equal ( True, False )
            ]
        , describe "queries"
            [ test "child is a direct child only" <|
                \_ ->
                    ( Query.findAll (Query.element (Query.tag "nav") |> Query.child (Query.tag "a")) page |> List.length
                    , Query.findAll (Query.element (Query.tag "header") |> Query.child (Query.tag "a")) page |> List.length
                    )
                        |> Expect.equal ( 2, 1 )
            , test "descendant is at any depth" <|
                \_ ->
                    Query.findAll (Query.element (Query.tag "header") |> Query.descendant (Query.tag "a")) page
                        |> List.length
                        |> Expect.equal 3
            , test "queries chain" <|
                \_ ->
                    Query.find
                        (Query.element (Query.class "filters")
                            |> Query.child (Query.tag "li")
                            |> Query.child (Query.text "tools")
                        )
                        page
                        |> Maybe.map Element.toString
                        |> Expect.equal (Just "<button class=\"filter\">tools</button>")
            , test "find gives the first in page order, even under a later parent" <|
                \_ ->
                    Html.div []
                        [ Html.section [] [ Html.div [ Attribute.class "a" ] [ Html.section [] [ Html.p [] [ Element.text "inner" ] ] ], Html.p [] [ Element.text "outer" ] ] ]
                        |> Query.find (Query.element (Query.tag "section") |> Query.child (Query.tag "p"))
                        |> Maybe.map Element.toString
                        |> Expect.equal (Just "<p>inner</p>")
            , test "findAll lists each element once, in page order" <|
                \_ ->
                    Html.div [] [ Html.div [] [ Html.span [] [ Element.text "1" ] ], Html.span [] [ Element.text "2" ] ]
                        |> Query.findAll (Query.element (Query.tag "div") |> Query.descendant (Query.tag "span"))
                        |> texts
                        |> Expect.equal [ "<span>1</span>", "<span>2</span>" ]
            , test "nothing found" <|
                \_ ->
                    ( Query.find (Query.element (Query.tag "table")) page
                    , Query.findPath (Query.element (Query.tag "table")) page
                    , Query.findAll (Query.element (Query.tag "table")) page
                    )
                        |> Expect.equal ( Nothing, Nothing, [] )
            ]
        , describe "paths"
            [ test "count text, and see through fragments, memos and keys" <|
                \_ ->
                    [ Query.findPath (Query.element (Query.text "inside")) page
                    , Query.findPath (Query.element (Query.testId "spliced")) page
                    , Query.findPath (Query.element (Query.tag "em")) page
                    , Query.findPath (Query.element (Query.id "keyed")) page
                    ]
                        |> Expect.equal [ Just [ 1, 1, 1 ], Just [ 1, 3 ], Just [ 1, 4 ], Just [ 1, 5, 0 ] ]
            , test "are the ones the page reports events at" <|
                \_ ->
                    Query.findPath (Query.element (Query.tag "button" |> Query.and (Query.text "tools"))) page
                        |> Maybe.map (\path -> Routing.route { path = path, name = "click", event = Encode.object [] } page)
                        |> Expect.equal (Just (Ok "tools"))
            , test "a fragment as the whole view is the node the page gets" <|
                \_ ->
                    Element.fragment [ Html.p [] [], Html.span [] [] ]
                        |> Query.findPath (Query.element (Query.tag "span"))
                        |> Expect.equal (Just [ 1 ])
            ]
        , describe "toReadableString"
            [ test "reads like CSS" <|
                \_ ->
                    Query.element (Query.tag "ul" |> Query.and (Query.class "filters"))
                        |> Query.child (Query.tag "li")
                        |> Query.descendant (Query.class "filter is-on" |> Query.and (Query.tag "button"))
                        |> Query.toReadableString
                        |> Expect.equal "ul.filters > li button.filter.is-on"
            , test "ids, attributes, styles and text" <|
                \_ ->
                    Query.element
                        (Query.text "Go"
                            |> Query.and (Query.aria "label" "Next")
                            |> Query.and (Query.id "next")
                            |> Query.and (Query.style "color" "red")
                            |> Query.and (Query.attribute "disabled" "")
                        )
                        |> Query.toReadableString
                        |> Expect.equal "#next[aria-label=\"Next\"][disabled][style*=\"color: red\"]:contains(\"Go\")"
            ]
        ]
