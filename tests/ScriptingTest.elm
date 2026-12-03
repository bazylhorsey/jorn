module ScriptingTest exposing (suite)

import Expect
import Jorn.Attribute as Attribute
import Jorn.Attribute.Svg as SvgAttr
import Jorn.Element as Element exposing (Element)
import Jorn.Element.Html as Html
import Jorn.Element.Svg as Svg
import Jorn.Patch as Patch
import Json.Encode as Encode
import Test exposing (Test, describe, test)


suite : Test
suite =
    describe "attributes and properties that run JavaScript"
        [ test "on... attributes are left out, whatever their case" <|
            \_ ->
                Html.button [ Attribute.attribute "onclick" "alert(1)", Attribute.attribute "OnMouseOver" "alert(2)", Attribute.id "go" ] []
                    |> Element.toString
                    |> Expect.equal "<button id=\"go\"></button>"
        , test "javascript: URLs become empty" <|
            \_ ->
                [ Html.a [ Attribute.href "javascript:alert(1)" ] []
                , Html.a [ Attribute.href "  JavaScript:alert(1)" ] []
                , Html.a [ Attribute.href "java\tscript:alert(1)" ] []
                , Html.a [ Attribute.href "\u{0001}javascript:alert(1)" ] []
                , Html.iframe [ Attribute.src "data:text/html,<script>alert(1)</script>" ] []
                , Html.form [ Attribute.action "javascript:alert(1)" ] []
                , Html.button [ Attribute.formaction "JAVASCRIPT:alert(1)" ] []
                , Html.a [ Attribute.attribute "HREF" "javascript:alert(1)" ] []
                ]
                    |> List.map Element.toString
                    |> Expect.equal
                        [ "<a href=\"\"></a>"
                        , "<a href=\"\"></a>"
                        , "<a href=\"\"></a>"
                        , "<a href=\"\"></a>"
                        , "<iframe src=\"\"></iframe>"
                        , "<form action=\"\"></form>"
                        , "<button formaction=\"\"></button>"
                        , "<a HREF=\"\"></a>"
                        ]
        , test "and so do SVG animations that would set one, or set a handler" <|
            \_ ->
                Svg.a []
                    [ Svg.set [ SvgAttr.attributeName "href", SvgAttr.to "javascript:alert(1)" ] []
                    , Svg.animate [ SvgAttr.attributeName "href", SvgAttr.values "/home; javascript:alert(1)" ] []
                    , Svg.animate [ SvgAttr.attributeName "href", SvgAttr.values "/home;/about" ] []
                    , Svg.set [ SvgAttr.attributeName "onclick", SvgAttr.to "alert(1)" ] []
                    ]
                    |> Element.toString
                    |> Expect.equal
                        ("<a><set attributeName=\"href\" to=\"\"></set>"
                            ++ "<animate attributeName=\"href\" values=\"\"></animate>"
                            ++ "<animate attributeName=\"href\" values=\"/home;/about\"></animate>"
                            ++ "<set attributeName=\"\" to=\"alert(1)\"></set></a>"
                        )
        , test "other URLs and other attributes are left alone" <|
            \_ ->
                [ Html.a [ Attribute.href "/javascript:notes" ] []
                , Html.a [ Attribute.href "https://example.com/?next=javascript:x" ] []
                , Html.img [ Attribute.src "data:image/png;base64,AAAA" ]
                , Html.p [ Attribute.title "javascript: the good parts" ] []
                , Html.input [ Attribute.value "javascript:void(0)" ]
                , Html.p [ Attribute.attribute "data-on" "yes" ] []
                ]
                    |> List.map Element.toString
                    |> Expect.equal
                        [ "<a href=\"/javascript:notes\"></a>"
                        , "<a href=\"https://example.com/?next=javascript:x\"></a>"
                        , "<img src=\"data:image/png;base64,AAAA\">"
                        , "<p title=\"javascript: the good parts\"></p>"
                        , "<input value=\"javascript:void(0)\">"
                        , "<p data-on=\"yes\"></p>"
                        ]
        , test "innerHTML and outerHTML properties never reach the page" <|
            \_ ->
                Patch.encodeHtml
                    (Html.div
                        [ Attribute.property "innerHTML" (Encode.string "<img src=x onerror=alert(1)>")
                        , Attribute.property "outerHTML" (Encode.string "<script>alert(1)</script>")
                        , Attribute.property "hidden" (Encode.bool True)
                        ]
                        []
                    )
                    |> Encode.encode 0
                    |> Expect.equal "{\"tag\":\"div\",\"namespace\":\"\",\"attrs\":{},\"props\":{\"hidden\":true},\"events\":{},\"children\":[]}"
        , test "properties named on... do, since JSON can't be a function" <|
            \_ ->
                Patch.encodeHtml (Element.element "status-light" [ Attribute.property "online" (Encode.bool True) ] [])
                    |> Encode.encode 0
                    |> Expect.equal "{\"tag\":\"status-light\",\"namespace\":\"\",\"attrs\":{},\"props\":{\"online\":true},\"events\":{},\"children\":[]}"
        , test "URL properties are checked like URL attributes" <|
            \_ ->
                Patch.encodeHtml (Html.a [ Attribute.property "href" (Encode.string " javascript:alert(1)") ] [])
                    |> Encode.encode 0
                    |> Expect.equal "{\"tag\":\"a\",\"namespace\":\"\",\"attrs\":{},\"props\":{\"href\":\"\"},\"events\":{},\"children\":[]}"
        , test "a diff never sends them either" <|
            \_ ->
                Patch.diff (link "/home" []) (link "javascript:alert(1)" [ Attribute.attribute "onclick" "alert(2)" ])
                    |> Patch.encode
                    |> Encode.encode 0
                    |> Expect.equal "[{\"op\":\"set-attr\",\"path\":[],\"name\":\"href\",\"value\":\"\"}]"
        , test "a page keeps the scripts its HTML has" <|
            \_ ->
                Html.html [] [ Html.body [] [ Html.script [ Attribute.type_ "module" ] [ Element.text "start()" ] ] ]
                    |> Element.toDocumentString
                    |> Expect.equal "<!doctype html><html><body><script type=\"module\">start()</script></body></html>"
        ]


link : String -> List (Attribute.Attribute msg) -> Element msg
link url more =
    Html.a (Attribute.href url :: more) []
