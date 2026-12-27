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
        , test "a root fragment's child is inside its wrapper, even when it's the only one" <|
            \_ ->
                Event.route (incoming [ 0 ] "click" noPayload)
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
                    |> Jorn.Patch.encodeElement
                    |> Encode.encode 0
                    |> Expect.equal """{"tag":"form","events":{"submit":{"preventDefault":true,"include":["formFields"]}}}"""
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
                Html.input [ Events.preventDefault (Events.advanced "keydown" (Events.map (\k -> { message = Typed k, preventDefault = False, stopPropagation = False }) Events.key)) ]
                    |> Jorn.Patch.encodeElement
                    |> Encode.encode 0
                    |> Expect.equal """{"tag":"input","events":{"keydown":{"preventDefault":true,"include":["key"],"advanced":true}}}"""
        , test "options wrap a handler of your own, and the result goes in an element's list" <|
            \_ ->
                Html.input
                    [ Attribute.id "name"
                    , Events.stopPropagation (Events.debounce 50 (onEnter Clicked))
                    , Events.custom "blur" (Events.preventDefault << Events.throttle 10) (Events.succeed Clicked)
                    , if True then
                        Events.onFocus Clicked

                      else
                        Attribute.none
                    ]
                    |> Jorn.Patch.encodeElement
                    |> Encode.encode 0
                    |> Expect.equal
                        ("{\"tag\":\"input\",\"attrs\":{\"id\":\"name\"},\"events\":{"
                            ++ "\"blur\":{\"preventDefault\":true,\"throttle\":10},"
                            ++ "\"focus\":{},"
                            ++ "\"keydown\":{\"stopPropagation\":true,\"include\":[\"key\"],\"debounce\":50}}}"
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
        , describe "decoders"
            [ test "know every field they read, in order and once each" <|
                \_ ->
                    [ Events.succeed ""
                    , Events.key
                    , Events.map3 (\a b c -> a ++ b ++ c) Events.key (Events.field "code" Decode.string) Events.key
                    , Events.map4 (\a b c d -> a ++ b ++ c ++ d) (text "a") (text "b") (text "c") (text "d")
                    , Events.map5 (\a b c d e -> a ++ b ++ c ++ d ++ e) (text "a") (text "b") (text "c") (text "d") (text "e.f")
                    , Events.succeed (++) |> Events.andMap (text "a") |> Events.andMap (text "b")
                    , Events.oneOf [ text "a", Events.map (\_ -> "") Events.targetChecked, Events.succeed "" ]
                    , Events.filterMap (\_ -> Nothing) (text "a")
                    , Events.map (\_ -> "") Events.formFields
                    ]
                        |> List.map reads
                        |> Expect.equal
                            [ Just []
                            , Just [ "key" ]
                            , Just [ "key", "code" ]
                            , Just [ "a", "b", "c", "d" ]
                            , Just [ "a", "b", "c", "d", "e.f" ]
                            , Just [ "a", "b" ]
                            , Just [ "a", "target.checked" ]
                            , Just [ "a" ]
                            , Just [ "formFields" ]
                            ]
            , test "read the same from the whole event as from the fields a server gets" <|
                \_ ->
                    let
                        everything =
                            """{"a":"1","b":"2","c":"3","d":"4","e":{"f":"5","g":"no"},"touches":[{"id":"t0"},{"id":"t1"}],"key":"k","target":{"value":"v","checked":true},"formFields":[["n","v"]]}"""
                                |> Decode.decodeString Decode.value
                                |> Result.withDefault Encode.null

                        agree decoder =
                            let
                                input =
                                    Html.input [ Events.on "x" decoder ]

                                sent =
                                    Event.pick (reads decoder |> Maybe.withDefault []) everything
                            in
                            ( Event.route (incoming [] "x" everything) input, Event.route (incoming [] "x" sent) input )
                    in
                    [ Events.map5 (\a b c d e -> a ++ b ++ c ++ d ++ e) (text "a") (text "b") (text "c") (text "d") (text "e.f")
                    , Events.succeed (\a b c -> a ++ b ++ c) |> Events.andMap (text "a") |> Events.andMap (text "touches.1.id") |> Events.andMap Events.key
                    , Events.oneOf [ text "missing", text "e.missing", text "b" ]
                    , Events.map2 (\value fields -> value ++ String.join "," (List.map Tuple.first fields)) Events.targetValue Events.formFields
                    ]
                        |> List.map agree
                        |> Expect.equal ([ "12345", "1t1k", "2", "vn" ] |> List.map (\read -> ( Ok read, Ok read )))
            , test "ignoring an event isn't failing to read one" <|
                \_ ->
                    let
                        press fields =
                            Event.route (incoming [] "keydown" (Encode.object fields)) (Html.input [ onEnter Clicked ])
                    in
                    ( press [ ( "key", Encode.string "Enter" ) ]
                    , press [ ( "key", Encode.string "a" ) ]
                    , case press [] of
                        Err (DecodeFailed name _) ->
                            name

                        _ ->
                            "no failure"
                    )
                        |> Expect.equal ( Ok Clicked, Err (Ignored "keydown"), "keydown" )
            , test "one of several choices ignoring an event is enough to ignore it" <|
                \_ ->
                    Html.input [ Events.on "keydown" (Events.oneOf [ Events.filterMap (\_ -> Nothing) Events.key, text "missing" ]) ]
                        |> Event.route (incoming [] "keydown" (Encode.object [ ( "key", Encode.string "a" ) ]))
                        |> Expect.equal (Err (Ignored "keydown"))
            , test "an advanced handler sends the fields it reads too" <|
                \_ ->
                    Event.included (incoming [] "keydown" noPayload) enterOrEscape
                        |> Expect.equal (Just [ "key" ])
            ]
        , describe "what a server gets"
            [ test "the fields a handler reads" <|
                \_ ->
                    [ Event.included (incoming [ 1, 0 ] "input" noPayload) view
                    , Event.included (incoming [ 1, 1 ] "click" noPayload) view
                    , Event.included (incoming [ 1, 1 ] "input" noPayload) view
                    , Event.included (incoming [ 9 ] "click" noPayload) view
                    , Event.included (incoming [] "keydown" noPayload) (Html.input [ Events.on "keydown" (Events.map2 (\k code -> Typed (k ++ code)) Events.key (Events.field "code" Decode.string)) ])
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
    Events.on "keydown"
        (Events.filterMap
            (\key ->
                if key == "Enter" then
                    Just msg

                else
                    Nothing
            )
            Events.key
        )


{-| A field of text.
-}
text : String -> Events.Decoder String
text path =
    Events.field path Decode.string


{-| The fields a page would send for a handler with this decoder.
-}
reads : Events.Decoder String -> Maybe (List String)
reads decoder =
    Event.included (incoming [] "x" noPayload) (Html.input [ Events.on "x" decoder ])


enterOrEscape : Element Msg
enterOrEscape =
    Html.input
        [ Events.advanced "keydown"
            (Events.map
                (\k ->
                    { message = Typed k
                    , preventDefault = k == "Enter"
                    , stopPropagation = k == "Escape"
                    }
                )
                Events.key
            )
        ]
