module EffectTest exposing (suite)

import Expect
import Jorn.Effect as Effect
import Jorn.Internal.Effect as Internal exposing (Item(..))
import Jorn.Internal.Navigation exposing (Key(..))
import Jorn.Navigation as Navigation
import Json.Decode as Decode
import Json.Encode as Encode
import Test exposing (Test, describe, test)


{-| Commands can't be inspected, so describe each item by what can be seen.
-}
describeItems : Internal.Effect msg -> List String
describeItems (Internal.Effect items) =
    List.map
        (\item ->
            case item of
                Command _ ->
                    "command"

                Client instruction ->
                    Encode.encode 0 instruction

                Call name payload _ ->
                    "call " ++ name ++ " " ++ Encode.encode 0 payload

                Navigate instruction ->
                    "navigate " ++ Encode.encode 0 instruction

                BeforePaint msg ->
                    "before " ++ Debug.toString msg

                AfterPaint msg ->
                    "after " ++ Debug.toString msg

                Provide key value ->
                    "provide " ++ key ++ " " ++ Encode.encode 0 value

                Subscribe key _ ->
                    "subscribe " ++ key

                Unsubscribe key ->
                    "unsubscribe " ++ key
        )
        items


suite : Test
suite =
    describe "Jorn.Effect"
        [ test "none is empty and batch keeps order" <|
            \_ ->
                Effect.batch [ Effect.none, Effect.afterPaint 1, Effect.batch [ Effect.beforePaint 2, Effect.fromCmd Cmd.none ] ]
                    |> describeItems
                    |> Expect.equal [ "after 1", "before 2", "command" ]
        , test "map reaches paint messages" <|
            \_ ->
                Effect.batch [ Effect.beforePaint 1, Effect.afterPaint 2, Effect.focus "x" ]
                    |> Effect.map ((*) 10)
                    |> describeItems
                    |> Expect.equal [ "before 10", "after 20", """{"effect":"focus","id":"x"}""" ]
        , test "golden patcher instructions" <|
            \_ ->
                Effect.batch
                    [ Effect.focus "a"
                    , Effect.blur "b"
                    , Effect.scrollIntoView "c"
                    , Effect.event "saved" (Encode.int 1)
                    , Effect.client "copy" (Encode.string "x")
                    ]
                    |> describeItems
                    |> Expect.equal
                        [ """{"effect":"focus","id":"a"}"""
                        , """{"effect":"blur","id":"b"}"""
                        , """{"effect":"scroll-into-view","id":"c"}"""
                        , """{"effect":"event","name":"saved","detail":1}"""
                        , """{"effect":"client","name":"copy","payload":"x"}"""
                        ]
        , test "golden navigation instructions" <|
            \_ ->
                Effect.batch
                    [ Navigation.pushUrl Key "/about"
                    , Navigation.replaceUrl Key "?page=2"
                    , Navigation.back Key 2
                    , Navigation.forward Key 1
                    , Navigation.back Key 0
                    , Navigation.load "https://example.com/"
                    , Navigation.reload
                    , Navigation.reloadAndSkipCache
                    ]
                    |> Effect.map identity
                    |> describeItems
                    |> Expect.equal
                        [ """navigate {"push":"/about"}"""
                        , """navigate {"replace":"?page=2"}"""
                        , """navigate {"go":-2}"""
                        , """navigate {"go":1}"""
                        , """navigate {"load":"https://example.com/"}"""
                        , """navigate {"reload":false}"""
                        , """navigate {"reload":true}"""
                        ]
        , test "loading an address that would run script does nothing" <|
            \_ ->
                Effect.batch
                    [ Navigation.load "javascript:alert(1)"
                    , Navigation.load " \tJavaScript:alert(1)"
                    , Navigation.load "data:text/html,<script>alert(1)</script>"
                    , Navigation.load "data:image/png;base64,AAAA"
                    ]
                    |> Effect.map identity
                    |> describeItems
                    |> Expect.equal [ """navigate {"load":"data:image/png;base64,AAAA"}""" ]
        , test "contexts are provided, subscribed to and let go of by key" <|
            \_ ->
                Effect.batch
                    [ Effect.provide "theme" (Encode.string "dark")
                    , Effect.subscribe "user" Decode.string
                    , Effect.unsubscribe "user"
                    ]
                    |> describeItems
                    |> Expect.equal [ "provide theme \"dark\"", "subscribe user", "unsubscribe user" ]
        , test "a context's value becomes a message, through map" <|
            \_ ->
                case Effect.map String.length (Effect.subscribe "user" Decode.string) of
                    Internal.Effect [ Subscribe "user" decoder ] ->
                        Decode.decodeString decoder "\"Jorn\""
                            |> Expect.equal (Ok 4)

                    _ ->
                        Expect.fail "expected one subscription"
        , test "a call carries its name and payload, and its number comes later" <|
            \_ ->
                Effect.batch [ Effect.call "measure" (Encode.string "chart") Decode.int identity, Effect.focus "a" ]
                    |> describeItems
                    |> Expect.equal [ """call measure "chart\"""", """{"effect":"focus","id":"a"}""" ]
        , test "the page's answer to a call becomes a message, through map" <|
            \_ ->
                case Effect.map (Result.map ((*) 2)) (Effect.call "measure" Encode.null width identity) of
                    Internal.Effect [ Call _ _ toMsg ] ->
                        [ """{"call":1,"value":{"width":3}}"""
                        , """{"call":1,"value":null}"""
                        , """{"call":1}"""
                        , """{"call":1,"value":"wide"}"""
                        , """{"call":1,"error":"Permission denied"}"""
                        , """{"call":1,"missing":true}"""
                        ]
                            |> List.map (Decode.decodeString Decode.value >> Result.map (toMsg >> describeResult) >> Result.withDefault "not JSON")
                            |> Expect.equal [ "ok 6", "ok 0", "ok 0", "bad value", "failed: Permission denied", "not registered" ]

                    _ ->
                        Expect.fail "expected one call"
        ]


width : Decode.Decoder Int
width =
    Decode.oneOf [ Decode.field "width" Decode.int, Decode.null 0 ]


describeResult : Result Effect.CallError Int -> String
describeResult result =
    case result of
        Ok value ->
            "ok " ++ String.fromInt value

        Err Effect.NotRegistered ->
            "not registered"

        Err (Effect.Failed message) ->
            "failed: " ++ message

        Err (Effect.BadValue _) ->
            "bad value"
