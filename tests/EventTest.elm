module EventTest exposing (suite)

import Expect
import Jorn.Attribute as Attribute exposing (Attr)
import Jorn.Element as Element exposing (Element)
import Jorn.Element.Html as Html
import Jorn.Element.Keyed as Keyed
import Jorn.Event as Events
import Jorn.Internal.Event as Event exposing (Error(..))
import Jorn.Patch
import Json.Decode as Decode
import Json.Encode as Encode
import Test exposing (Test, describe, test)


type Msg
    = Clicked
    | Typed String
    | Child Int
    | Submitted (List ( String, String ))
    | Wrapped Msg


view : Element Msg
view =
    Html.div []
        [ Element.text "header"
        , Html.form []
            [ Html.input [ Events.onInput Typed ]
            , Html.button [ Events.onClick Clicked ] [ Element.text "go" ]
            ]
        , Element.map Child (Html.button [ Events.onClick 7 ] [])
        ]


incoming : List Int -> String -> Encode.Value -> Event.Incoming
incoming =
    Event.Incoming


noPayload : Encode.Value
noPayload =
    Encode.object []


suite : Test
suite =
    describe "Jorn.Event"
        [ test "onDoubleClick hears dblclick" <|
            \_ ->
                Event.route (incoming [ 0 ] "dblclick" noPayload) (Html.div [] [ Html.p [ Events.onDoubleClick Clicked ] [] ])
                    |> Expect.equal (Ok Clicked)
        , test "routes a click to a nested handler" <|
            \_ ->
                Event.route (incoming [ 1, 1 ] "click" noPayload) view
                    |> Expect.equal (Ok Clicked)
        , test "decodes the included payload" <|
            \_ ->
                Event.route
                    (incoming [ 1, 0 ] "input" (Encode.object [ ( "target", Encode.object [ ( "value", Encode.string "hi" ) ] ) ]))
                    view
                    |> Expect.equal (Ok (Typed "hi"))
        , test "routes to a raw element's own handler" <|
            \_ ->
                Event.route (incoming [ 0 ] "click" noPayload) (Html.div [] [ Element.unsafeRawHtml "" "div" [ Events.onClick Clicked ] "<p>hi</p>" ])
                    |> Expect.equal (Ok Clicked)
        , test "never routes into raw content" <|
            \_ ->
                Event.route (incoming [ 0, 0 ] "click" noPayload) (Html.div [] [ Element.unsafeRawHtml "" "div" [ Events.onClick Clicked ] "<p>hi</p>" ])
                    |> Expect.equal (Err (NodeNotFound [ 0, 0 ]))
        , test "routes through map" <|
            \_ ->
                Event.route (incoming [ 2 ] "click" noPayload) view
                    |> Expect.equal (Ok (Child 7))
        , test "the last handler for an event wins" <|
            \_ ->
                Event.route (incoming [] "click" noPayload)
                    (Html.button [ Events.onClick Clicked, Events.onClick (Child 1) ] [])
                    |> Expect.equal (Ok (Child 1))
        , test "missing node" <|
            \_ ->
                Event.route (incoming [ 9 ] "click" noPayload) view
                    |> Expect.equal (Err (NodeNotFound [ 9 ]))
        , test "negative index is not the first child" <|
            \_ ->
                Event.route (incoming [ -1 ] "click" noPayload) view
                    |> Expect.equal (Err (NodeNotFound [ -1 ]))
        , test "path through a text node" <|
            \_ ->
                Event.route (incoming [ 0, 0 ] "click" noPayload) view
                    |> Expect.equal (Err (NodeNotFound [ 0, 0 ]))
        , test "no handler for that event" <|
            \_ ->
                Event.route (incoming [ 1, 1 ] "input" noPayload) view
                    |> Expect.equal (Err (NoHandler [ 1, 1 ] "input"))
        , test "payload that does not decode" <|
            \_ ->
                case Event.route (incoming [ 1, 0 ] "input" noPayload) view of
                    Err (DecodeFailed "input" _) ->
                        Expect.pass

                    other ->
                        Expect.fail ("expected DecodeFailed, got " ++ Debug.toString other)
        , test "decodes the client message shape" <|
            \_ ->
                """{"path":[1,1],"name":"click","event":{}}"""
                    |> Decode.decodeString Event.decoder
                    |> Result.map (\e -> Event.route e view)
                    |> Expect.equal (Ok (Ok Clicked))
        , test "paths count a fragment's children as the parent's own" <|
            \_ ->
                Event.route (incoming [ 3 ] "click" noPayload)
                    (Html.div []
                        [ Element.none
                        , Element.text "a"
                        , Element.fragment [ Element.text "b", Element.fragment [ Element.none, Element.text "c" ] ]
                        , Element.fragment [ Html.button [ Events.onClick Clicked ] [] ]
                        ]
                    )
                    |> Expect.equal (Ok Clicked)
        , test "routes into a fragment at the root" <|
            \_ ->
                Event.route (incoming [ 1 ] "click" noPayload)
                    (Element.fragment [ Element.text "a", Html.button [ Events.onClick Clicked ] [] ])
                    |> Expect.equal (Ok Clicked)
        , test "a root fragment with one child is that child" <|
            \_ ->
                Event.route (incoming [] "click" noPayload)
                    (Element.fragment [ Element.none, Html.button [ Events.onClick Clicked ] [] ])
                    |> Expect.equal (Ok Clicked)
        , test "routes to keyed children by their position on screen" <|
            \_ ->
                Event.route (incoming [ 1 ] "click" noPayload)
                    (Keyed.ul [] [ ( "b", Html.li [] [] ), ( "a", Html.li [ Events.onClick Clicked ] [] ) ])
                    |> Expect.equal (Ok Clicked)
        , test "keyboard handlers decode the key" <|
            \_ ->
                Event.route (incoming [] "keydown" (Encode.object [ ( "key", Encode.string "Enter" ) ]))
                    (Html.input [ Events.onKeydown Typed ])
                    |> Expect.equal (Ok (Typed "Enter"))
        , test "onChange decodes the committed value" <|
            \_ ->
                Event.route (incoming [] "change" (Encode.object [ ( "target", Encode.object [ ( "value", Encode.string "b" ) ] ) ]))
                    (Html.select [ Events.onChange Typed ] [])
                    |> Expect.equal (Ok (Typed "b"))
        , test "onSubmitFields decodes the form's fields" <|
            \_ ->
                Event.route
                    (incoming [] "submit" (Encode.object [ ( "formFields", Encode.list (Encode.list Encode.string) [ [ "email", "a@b.c" ], [ "plan", "pro" ] ] ) ]))
                    (Html.form [ Events.onSubmitFields Submitted ] [])
                    |> Expect.equal (Ok (Submitted [ ( "email", "a@b.c" ), ( "plan", "pro" ) ]))
        , test "onSubmitFields prevents default and asks the page for the fields" <|
            \_ ->
                Html.form [ Events.onSubmitFields Submitted ] []
                    |> Jorn.Patch.encodeHtml
                    |> Encode.encode 0
                    |> Expect.equal """{"tag":"form","namespace":"","attrs":{},"props":{},"events":{"submit":{"preventDefault":true,"stopPropagation":false,"include":["formFields"]}},"children":[]}"""
        , test "an advanced handler answers with its message and what to prevent" <|
            \_ ->
                [ "Enter", "a", "Escape" ]
                    |> List.map (\k -> Event.decide (incoming [] "keydown" (Encode.object [ ( "key", Encode.string k ) ])) enterOrEscape)
                    |> Expect.equal
                        [ Ok { message = Typed "Enter", preventDefault = True, stopPropagation = False }
                        , Ok { message = Typed "a", preventDefault = False, stopPropagation = False }
                        , Ok { message = Typed "Escape", preventDefault = False, stopPropagation = True }
                        ]
        , test "an advanced handler routes like any other" <|
            \_ ->
                Event.route (incoming [] "keydown" (Encode.object [ ( "key", Encode.string "Enter" ) ])) enterOrEscape
                    |> Expect.equal (Ok (Typed "Enter"))
        , test "other handlers never ask to prevent anything" <|
            \_ ->
                Event.decide (incoming [] "submit" noPayload) (Html.form [ Events.onSubmit Clicked ] [])
                    |> Expect.equal (Ok { message = Clicked, preventDefault = False, stopPropagation = False })
        , test "map keeps an advanced handler's answer" <|
            \_ ->
                Event.decide (incoming [] "keydown" (Encode.object [ ( "key", Encode.string "Enter" ) ])) (Element.map Wrapped enterOrEscape)
                    |> Expect.equal (Ok { message = Wrapped (Typed "Enter"), preventDefault = True, stopPropagation = False })
        , test "an advanced handler tells the page to ask, and options still apply" <|
            \_ ->
                Html.input [ Events.include [ "key" ] (Events.preventDefault (Events.advanced "keydown" (Decode.map (\k -> { message = Typed k, preventDefault = False, stopPropagation = False }) Events.key))) ]
                    |> Jorn.Patch.encodeHtml
                    |> Encode.encode 0
                    |> Expect.equal """{"tag":"input","namespace":"","attrs":{},"props":{},"events":{"keydown":{"preventDefault":true,"stopPropagation":false,"include":["key"],"advanced":true}},"children":[]}"""
        , test "options wrap a handler of your own, and the result goes in an element's list" <|
            \_ ->
                Html.input
                    [ Attribute.id "name"
                    , Events.stopPropagation (Events.debounce 50 (onEnter Clicked))
                    , Events.custom "blur" (Events.preventDefault << Events.throttle 10) (Decode.succeed Clicked)
                    , if True then
                        Events.onFocus Clicked

                      else
                        Attribute.none
                    ]
                    |> Jorn.Patch.encodeHtml
                    |> Encode.encode 0
                    |> Expect.equal
                        ("{\"tag\":\"input\",\"namespace\":\"\",\"attrs\":{\"id\":\"name\"},\"props\":{},\"events\":{"
                            ++ "\"blur\":{\"preventDefault\":true,\"stopPropagation\":false,\"include\":[],\"throttle\":10},"
                            ++ "\"focus\":{\"preventDefault\":false,\"stopPropagation\":false,\"include\":[]},"
                            ++ "\"keydown\":{\"preventDefault\":false,\"stopPropagation\":true,\"include\":[\"key\"],\"debounce\":50}},\"children\":[]}"
                        )
        , test "routes through a memo to what it built" <|
            \_ ->
                Event.route (incoming [ 1, 0 ] "click" noPayload)
                    (Html.div []
                        [ Element.text "a"
                        , Element.memo [] (\() -> Html.p [] [ Html.button [ Events.onClick Clicked ] [] ])
                        ]
                    )
                    |> Expect.equal (Ok Clicked)
        , test "routes to a memo at the root" <|
            \_ ->
                Event.route (incoming [] "click" noPayload)
                    (Element.memo [] (\() -> Element.map Wrapped (Html.button [ Events.onClick Clicked ] [])))
                    |> Expect.equal (Ok (Wrapped Clicked))
        , test "errors render readably" <|
            \_ ->
                Event.errorToString (NoHandler [ 1, 1 ] "input")
                    |> Expect.equal "No \"input\" handler at path [1,1]"
        , describe "what a server gets"
            [ test "the fields a handler includes, merged from its options" <|
                \_ ->
                    [ Event.included (incoming [ 1, 0 ] "input" noPayload) view
                    , Event.included (incoming [ 1, 1 ] "click" noPayload) view
                    , Event.included (incoming [ 1, 1 ] "input" noPayload) view
                    , Event.included (incoming [ 9 ] "click" noPayload) view
                    , Event.included (incoming [] "keydown" noPayload) (Html.input [ Events.include [ "code" ] (Events.onKeydown Typed) ])
                    ]
                        |> Expect.equal [ Just [ "target.value" ], Just [], Nothing, Nothing, Just [ "key", "code" ] ]
            , test "only the included fields, in their nesting" <|
                \_ ->
                    """{"key":"a","code":"KeyA","target":{"value":"hi","id":"name","form":{"id":"f"}},"detail":null,"touches":[{"clientX":5}]}"""
                        |> Decode.decodeString Decode.value
                        |> Result.map
                            (Event.pick [ "key", "target.value", "target.form.id", "target.missing", "nowhere.deep", "detail", "touches.0.clientX", "__proto__.x", "constructor" ]
                                >> Encode.encode 0
                            )
                        |> Expect.equal (Ok """{"detail":null,"key":"a","target":{"form":{"id":"f"},"value":"hi"},"touches":{"0":{"clientX":5}}}""")
            , test "a later field goes inside an object an earlier one put there" <|
                \_ ->
                    """{"target":{"value":"hi","id":"name"}}"""
                        |> Decode.decodeString Decode.value
                        |> Result.map (Event.pick [ "target", "target.id" ] >> Encode.encode 0)
                        |> Expect.equal (Ok """{"target":{"id":"name","value":"hi"}}""")
            , test "nothing included, nothing sent" <|
                \_ ->
                    Event.pick [] (Encode.object [ ( "key", Encode.string "a" ) ])
                        |> Encode.encode 0
                        |> Expect.equal "{}"
            ]
        ]


{-| A handler of your own, typed so options can wrap it.
-}
onEnter : msg -> Attr listener msg
onEnter msg =
    Events.custom "keydown"
        (Events.include [ "key" ])
        (Events.key
            |> Decode.andThen
                (\key ->
                    if key == "Enter" then
                        Decode.succeed msg

                    else
                        Decode.fail "not Enter"
                )
        )


enterOrEscape : Element Msg
enterOrEscape =
    Html.input
        [ Events.advanced "keydown"
            (Decode.map
                (\k ->
                    { message = Typed k
                    , preventDefault = k == "Enter"
                    , stopPropagation = k == "Escape"
                    }
                )
                Events.key
            )
        ]
