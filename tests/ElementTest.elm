module ElementTest exposing (suite)

import Expect
import Jorn.Attribute as Attribute
import Jorn.Attribute.MathMl as MathAttr
import Jorn.Attribute.Svg as SvgAttr
import Jorn.Element as Element
import Jorn.Element.Html as Html
import Jorn.Element.MathMl as MathMl
import Jorn.Element.Svg as Svg
import Jorn.Internal.Vdom as Vdom
import Json.Encode as Encode
import Test exposing (Test, describe, test)


suite : Test
suite =
    describe "element helpers"
        [ test "SVG elements are in the SVG namespace" <|
            \_ ->
                [ Svg.svg [] [], Svg.circle [] [], Svg.feGaussianBlur [] [], Svg.text [] [] ]
                    |> List.map shape
                    |> Expect.equal
                        (List.map (\tag -> Just ( Svg.namespace, tag, Vdom.Normal )) [ "svg", "circle", "feGaussianBlur", "text" ])
        , test "SVG names that aren't valid Elm map to their real tags" <|
            \_ ->
                [ Svg.use_ [] [], Svg.missingGlyph [] [] ]
                    |> List.map shape
                    |> Expect.equal [ Just ( Svg.namespace, "use", Vdom.Normal ), Just ( Svg.namespace, "missing-glyph", Vdom.Normal ) ]
        , test "SVG attributes keep SVG's names" <|
            \_ ->
                Svg.svg [ SvgAttr.viewBox "0 0 10 10", SvgAttr.preserveAspectRatio "none" ]
                    [ Svg.circle [ SvgAttr.cx "5", SvgAttr.strokeWidth "2", SvgAttr.markerEnd "url(#arrow)" ] []
                    , Svg.feOffset [ SvgAttr.in_ "SourceAlpha", SvgAttr.stdDeviation "3" ] []
                    ]
                    |> Element.toString
                    |> Expect.equal "<svg preserveAspectRatio=\"none\" viewBox=\"0 0 10 10\"><circle cx=\"5\" marker-end=\"url(#arrow)\" stroke-width=\"2\"></circle><feOffset in=\"SourceAlpha\" stdDeviation=\"3\"></feOffset></svg>"
        , test "cite is an attribute" <|
            \_ ->
                Html.blockquote [ Attribute.cite "https://example.com/talk" ] []
                    |> Element.toString
                    |> Expect.equal "<blockquote cite=\"https://example.com/talk\"></blockquote>"
        , test "Html.svg and Svg.svg agree" <|
            \_ ->
                shape (Html.svg [] []) |> Expect.equal (shape (Svg.svg [] []))
        , test "MathML elements are in the MathML namespace" <|
            \_ ->
                [ MathMl.math [] [], MathMl.mi [] [], MathMl.mfrac [] [], MathMl.mmultiscripts [] [], MathMl.mprescripts [] [] ]
                    |> List.map shape
                    |> Expect.equal
                        (List.map (\tag -> Just ( MathMl.namespace, tag, Vdom.Normal )) [ "math", "mi", "mfrac", "mmultiscripts", "mprescripts" ])
        , test "annotationXml is <annotation-xml>" <|
            \_ ->
                shape (MathMl.annotationXml [] [])
                    |> Expect.equal (Just ( MathMl.namespace, "annotation-xml", Vdom.Normal ))
        , test "a MathML link is in the MathML namespace, and blanks a javascript: URL" <|
            \_ ->
                MathMl.math []
                    [ MathMl.a [ Attribute.href "/x" ] []
                    , MathMl.a [ Attribute.href "javascript:alert(1)" ] []
                    , MathMl.maction [ MathAttr.actiontype "toggle", MathAttr.selection 2 ] []
                    ]
                    |> Element.toString
                    |> Expect.equal "<math><a href=\"/x\"></a><a href=\"\"></a><maction actiontype=\"toggle\" selection=\"2\"></maction></math>"
        , test "MathML's yes and no are written out both ways" <|
            \_ ->
                MathMl.math [ MathAttr.display "block", MathAttr.displaystyle False ]
                    [ MathMl.mo [ MathAttr.stretchy False, MathAttr.largeop True, MathAttr.lspace "0.2em" ] [] ]
                    |> Element.toString
                    |> Expect.equal "<math display=\"block\" displaystyle=\"false\"><mo largeop=\"true\" lspace=\"0.2em\" stretchy=\"false\"></mo></math>"
        , test "a list counts from a number, or down" <|
            \_ ->
                Html.div [] [ Html.ol [ Attribute.start 3, Attribute.reversed True ] [], Html.ol [ Attribute.reversed False ] [] ]
                    |> Element.toString
                    |> Expect.equal "<div><ol reversed=\"\" start=\"3\"></ol><ol></ol></div>"
        , test "a boolean attribute that's off resets its property, by the property's name" <|
            \_ ->
                [ Attribute.allowfullscreen False, Attribute.nomodule False, Attribute.headingreset False, Attribute.default False ]
                    |> Expect.equal
                        (List.map (\name -> Attribute.property name (Encode.bool False)) [ "allowFullscreen", "noModule", "headingReset", "default" ])
        , test "attributes only the HTML parser reads have no property to reset" <|
            \_ ->
                Html.div []
                    [ Html.div [ Attribute.customelementregistry True ] []
                    , Html.template [ Attribute.shadowrootmode "open", Attribute.shadowrootcustomelementregistry True ] []
                    , Html.div [ Attribute.customelementregistry False, Attribute.shadowrootcustomelementregistry False ] []
                    ]
                    |> Expect.equal
                        (Html.div []
                            [ Html.div [ Attribute.attribute "customelementregistry" "" ] []
                            , Html.template [ Attribute.attribute "shadowrootmode" "open", Attribute.attribute "shadowrootcustomelementregistry" "" ] []
                            , Html.div [ Attribute.none, Attribute.none ] []
                            ]
                        )
        , test "an iframe's document is escaped into its attribute" <|
            \_ ->
                Html.iframe [ Attribute.sandbox "", Attribute.srcdoc "<p title=\"a\">b & c</p>" ] []
                    |> Element.toString
                    |> Expect.equal "<iframe sandbox=\"\" srcdoc=\"&lt;p title=&quot;a&quot;&gt;b &amp; c&lt;/p&gt;\"></iframe>"
        , test "an object's data is a URL, and an attribute of its own" <|
            \_ ->
                Html.div []
                    [ Html.object [ Attribute.objectData "/plan.pdf", Attribute.data "id" "7" ] []
                    , Html.object [ Attribute.objectData "javascript:alert(1)" ] []
                    ]
                    |> Element.toString
                    |> Expect.equal "<div><object data=\"/plan.pdf\" data-id=\"7\"></object><object data=\"\"></object></div>"
        , test "selectedcontent has no children, and an end tag" <|
            \_ ->
                Html.select [] [ Html.button [] [ Html.selectedcontent [ Attribute.class "chosen" ] ] ]
                    |> Element.toString
                    |> Expect.equal "<select><button><selectedcontent class=\"chosen\"></selectedcontent></button></select>"
        , test "Html.math and MathMl.math agree" <|
            \_ ->
                shape (Html.math [] []) |> Expect.equal (shape (MathMl.math [] []))
        , test "an element helper uses its tag name" <|
            \_ ->
                Html.blockquote [] []
                    |> shape
                    |> Expect.equal (Just ( "", "blockquote", Vdom.Normal ))
        , test "a trailing underscore isn't part of the tag" <|
            \_ ->
                Html.main_ [] []
                    |> shape
                    |> Expect.equal (Just ( "", "main", Vdom.Normal ))
        , test "void elements are marked void and have no children" <|
            \_ ->
                [ Html.area [], Html.base [], Html.br [], Html.col [], Html.embed [], Html.hr [], Html.img [], Html.input [], Html.link [], Html.meta [], Html.source [], Html.track [], Html.wbr [] ]
                    |> List.map shape
                    |> Expect.equal
                        (List.map (\tag -> Just ( "", tag, Vdom.Void ))
                            [ "area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "source", "track", "wbr" ]
                        )
        , test "svg and math start their own namespaces" <|
            \_ ->
                [ Html.svg [] [], Html.math [] [] ]
                    |> List.map shape
                    |> Expect.equal
                        [ Just ( "http://www.w3.org/2000/svg", "svg", Vdom.Normal )
                        , Just ( "http://www.w3.org/1998/Math/MathML", "math", Vdom.Normal )
                        ]
        , test "advanced builds the same element as a helper" <|
            \_ ->
                Element.advanced { namespace = "", tag = "br", closing = Element.Void } [] []
                    |> shape
                    |> Expect.equal (shape (Html.br []))
        ]


shape : Element.Element msg -> Maybe ( String, String, Vdom.Closing )
shape element =
    case element of
        Vdom.Element namespace tag closing _ children ->
            if closing == Vdom.Void && not (List.isEmpty children) then
                Nothing

            else
                Just ( namespace, tag, closing )

        _ ->
            Nothing
