module Jorn.Dev.Query exposing
    ( Query, element, child, descendant
    , Selector, and, tag, namespaced, attribute, class, style, id, data, testId, aria, text
    , find, findPath, findAll, has, matches
    , toReadableString
    )

{-| Find elements in a view, for tests. A view is plain data, so a test can
look inside it without a browser:

    import Expect
    import Jorn.Dev.Query as Query
    import Test exposing (test)

    test "the cart shows its total" <|
        \_ ->
            view { items = 3 }
                |> Query.find (Query.element (Query.testId "total"))
                |> Maybe.map Element.toReadableString
                |> Expect.equal (Just "<p data-test-id=\"total\">3 items</p>")

A `Selector` describes one element, like a tag, a class or some text. A
`Query` says where to look for it: anywhere, among the children of what
another query finds, or anywhere under it. `Jorn.Dev.Simulate` uses queries to
pick the element an event fires on.

The view is searched as the page will show it: fragments are spliced into
their parents, memos are built, and a view's root is the node the page gets.


# Queries

@docs Query, element, child, descendant


# Selectors

@docs Selector, and, tag, namespaced, attribute, class, style, id, data, testId, aria, text


# Searching

@docs find, findPath, findAll, has, matches


# Printing

@docs toReadableString

-}

import Dict exposing (Dict)
import Jorn.Element exposing (Element)
import Jorn.Internal.Vdom as Vdom



-- QUERIES


{-| Where to look for elements, and what they look like.
-}
type Query
    = FindElement Selector
    | FindChild Query Selector
    | FindDescendant Query Selector


{-| What one element looks like. Combine several with `and`.
-}
type Selector
    = All (List Selector)
    | Type String String
    | HasAttribute String String
    | HasClass String
    | HasStyle String String
    | HasText String


{-| Any element in the view that matches the selector, the view's root
included:

    Query.element (Query.tag "button")

-}
element : Selector -> Query
element =
    FindElement


{-| The direct children of what the first query finds that match the
selector, like CSS's `>`:

    Query.element (Query.class "menu")
        |> Query.child (Query.tag "li")

-}
child : Selector -> Query -> Query
child selector parent =
    FindChild parent selector


{-| Anything under what the first query finds that matches the selector, at
any depth, like a space in CSS:

    Query.element (Query.tag "form")
        |> Query.descendant (Query.tag "button")

-}
descendant : Selector -> Query -> Query
descendant selector parent =
    FindDescendant parent selector



-- SELECTORS


{-| Both selectors at once, like a `button` with the class `primary`:

    Query.tag "button"
        |> Query.and (Query.class "primary")

Chain as many as you need. When a selector gets long, a `testId` on the
element is often clearer.

-}
and : Selector -> Selector -> Selector
and second first =
    All (flattenAll [ first, second ])


flattenAll : List Selector -> List Selector
flattenAll selectors =
    List.concatMap
        (\selector ->
            case selector of
                All nested ->
                    flattenAll nested

                _ ->
                    [ selector ]
        )
        selectors


{-| An HTML element by its tag, like `"div"` or `"button"`. For SVG and
MathML elements, use `namespaced`.
-}
tag : String -> Selector
tag name =
    Type "" name


{-| An element in an XML namespace by its tag:

    Query.namespaced Svg.namespace "circle"

-}
namespaced : String -> String -> Selector
namespaced namespace name =
    Type namespace name


{-| An element with this attribute and value. With an empty value, any
element with the attribute matches, whatever its value, so
`Query.attribute "disabled" ""` finds disabled elements.

Only attributes count. A value set with `Attribute.property` isn't one.

-}
attribute : String -> String -> Selector
attribute =
    HasAttribute


{-| An element with this class among its classes. Several classes separated
by spaces all have to be there, in any order. To match the whole `class`
attribute exactly, use `attribute "class"`.
-}
class : String -> Selector
class =
    HasClass


{-| An element with this inline style, like `Query.style "color" "red"`. With
an empty value, any element that sets the property matches, whatever the
value.
-}
style : String -> String -> Selector
style =
    HasStyle


{-| An element by its `id`: `Query.id "search"`.
-}
id : String -> Selector
id =
    HasAttribute "id"


{-| An element with a `data-*` attribute: `Query.data "open" "true"` finds
`data-open="true"`.
-}
data : String -> String -> Selector
data name value =
    HasAttribute ("data-" ++ name) value


{-| An element marked for tests with `data-test-id`, the same as
`Query.data "test-id"`.
-}
testId : String -> Selector
testId =
    data "test-id"


{-| An element with an `aria-*` attribute: `Query.aria "label" "Close"`
finds `aria-label="Close"`.
-}
aria : String -> String -> Selector
aria name value =
    HasAttribute ("aria-" ++ name) value


{-| An element whose text is exactly this, including the text of inline
children like `span`, `a` and `strong`, but not of block children like `p` or
`div`. So in

    Html.p [] [ Element.text "Hello, ", Html.strong [] [ Element.text "Joe" ], Element.text "!" ]

the `p` matches `Query.text "Hello, Joe!"`. Whitespace has to match too.

Whether a child is inline comes from its tag, or from an inline
`display: inline` style. A stylesheet can't be seen from a test, so an
element made inline there still counts as a block.

-}
text : String -> Selector
text =
    HasText



-- SEARCHING


{-| The first element the query finds, in the order the elements appear on
the page.

    Query.find (Query.element (Query.testId "total")) (view model)

-}
find : Query -> Element msg -> Maybe (Element msg)
find query view =
    firstMatch query view |> Maybe.map Tuple.second


{-| Where the first element the query finds is: the index of each child on
the way down from the view's root, counting text, the same path the page
reports events with. `[]` is the root itself.

    Html.ul []
        [ Html.li [] [ Element.text "One" ]
        , Html.li [ Attribute.class "on" ] [ Element.text "Two" ]
        ]
        |> Query.findPath (Query.element (Query.class "on"))
    --> Just [ 1 ]

-}
findPath : Query -> Element msg -> Maybe (List Int)
findPath query view =
    firstMatch query view |> Maybe.map Tuple.first


{-| Every element the query finds, in the order they appear on the page:

    view model
        |> Query.findAll (Query.element (Query.tag "li"))
        |> List.length
        |> Expect.equal 3

-}
findAll : Query -> Element msg -> List (Element msg)
findAll query view =
    walk query [] [] (resolve (Vdom.root view)) []
        |> List.reverse
        |> List.map Tuple.second


{-| Whether the element, or anything in it, matches the selector:

    view model
        |> Query.has (Query.text "Saved")
        |> Expect.equal True

-}
has : Selector -> Element msg -> Bool
has selector view =
    case firstMatch (element selector) view of
        Just _ ->
            True

        Nothing ->
            False


{-| Whether the element itself matches the selector:

    Query.matches (Query.class "active") tab

-}
matches : Selector -> Element msg -> Bool
matches selector view =
    case resolve (Vdom.root view) of
        (Vdom.Element _ _ _ _ _) as node ->
            matchesNode selector node

        (Vdom.Raw _ _ _ _) as node ->
            matchesNode selector node

        _ ->
            False


firstMatch : Query -> Element msg -> Maybe ( List Int, Element msg )
firstMatch query view =
    firstIn query [] [] [ resolve (Vdom.root view) ] 0


{-| Depth first, in page order, stopping at the first match. `ancestors` is
nearest first, `path` is reversed.
-}
firstIn : Query -> List (Element msg) -> List Int -> List (Element msg) -> Int -> Maybe ( List Int, Element msg )
firstIn query ancestors path nodes index =
    case nodes of
        [] ->
            Nothing

        node :: rest ->
            let
                here =
                    if List.isEmpty path && List.isEmpty ancestors then
                        []

                    else
                        index :: path
            in
            if found query ancestors node then
                Just ( List.reverse here, node )

            else
                case firstIn query (node :: ancestors) here (children node) 0 of
                    Just result ->
                        Just result

                    Nothing ->
                        firstIn query ancestors path rest (index + 1)


walk : Query -> List (Element msg) -> List Int -> Element msg -> List ( List Int, Element msg ) -> List ( List Int, Element msg )
walk query ancestors path node acc =
    let
        withNode =
            if found query ancestors node then
                ( List.reverse path, node ) :: acc

            else
                acc
    in
    List.foldl
        (\next ( index, soFar ) -> ( index + 1, walk query (node :: ancestors) (index :: path) next soFar ))
        ( 0, withNode )
        (children node)
        |> Tuple.second


{-| Whether the query finds this node, given its ancestors, nearest first.
-}
found : Query -> List (Element msg) -> Element msg -> Bool
found query ancestors node =
    case query of
        FindElement selector ->
            isElement node && matchesNode selector node

        FindChild parent selector ->
            case ancestors of
                above :: further ->
                    isElement node && matchesNode selector node && found parent further above

                [] ->
                    False

        FindDescendant parent selector ->
            isElement node && matchesNode selector node && anyAncestor parent ancestors


anyAncestor : Query -> List (Element msg) -> Bool
anyAncestor query ancestors =
    case ancestors of
        [] ->
            False

        above :: further ->
            found query further above || anyAncestor query further


isElement : Element msg -> Bool
isElement node =
    case node of
        Vdom.Element _ _ _ _ _ ->
            True

        Vdom.Raw _ _ _ _ ->
            True

        _ ->
            False


{-| A node as the page has it: memos built and keys taken off.
-}
resolve : Element msg -> Element msg
resolve node =
    case node of
        Vdom.Memo _ view ->
            resolve (Vdom.root (view ()))

        Vdom.Keyed _ wrapped ->
            resolve wrapped

        _ ->
            node


children : Element msg -> List (Element msg)
children node =
    case node of
        Vdom.Element _ _ _ _ kids ->
            List.map resolve (Vdom.flatten kids)

        _ ->
            []



-- MATCHING


matchesNode : Selector -> Element msg -> Bool
matchesNode selector node =
    case ( selector, node ) of
        ( All selectors, _ ) ->
            List.all (\one -> matchesNode one node) selectors

        ( Type namespace name, Vdom.Element ns tag_ _ _ _ ) ->
            namespace == ns && name == tag_

        ( Type namespace name, Vdom.Raw ns tag_ _ _ ) ->
            namespace == ns && name == tag_

        ( HasText content, Vdom.Element _ _ _ _ _ ) ->
            textContent False node "" == content

        ( HasText _, _ ) ->
            False

        _ ->
            case attributesOf node of
                Just attributes ->
                    matchesAttributes selector attributes

                Nothing ->
                    False


attributesOf : Element msg -> Maybe (Dict String String)
attributesOf node =
    case node of
        Vdom.Element _ _ _ attributes _ ->
            Just (Vdom.facts attributes).attrs

        Vdom.Raw _ _ attributes _ ->
            Just (Vdom.facts attributes).attrs

        _ ->
            Nothing


matchesAttributes : Selector -> Dict String String -> Bool
matchesAttributes selector attributes =
    case selector of
        HasAttribute name "" ->
            Dict.member name attributes

        HasAttribute name value ->
            Dict.get name attributes == Just value

        HasClass names ->
            let
                present =
                    Dict.get "class" attributes
                        |> Maybe.map String.words
                        |> Maybe.withDefault []
            in
            List.all (\name -> List.member name present) (String.words names)

        HasStyle name value ->
            styles attributes
                |> List.any (\( property, set ) -> property == name && (value == "" || set == value))

        _ ->
            False


{-| The declarations in an element's `style`, trimmed.
-}
styles : Dict String String -> List ( String, String )
styles attributes =
    Dict.get "style" attributes
        |> Maybe.withDefault ""
        |> String.split ";"
        |> List.filterMap
            (\declaration ->
                case String.indexes ":" declaration of
                    at :: _ ->
                        Just ( String.trim (String.left at declaration), String.trim (String.dropLeft (at + 1) declaration) )

                    [] ->
                        Nothing
            )


{-| The text a node shows, with inline children's text and without block
children's. `inline` says whether the node sits inside the one being read.
-}
textContent : Bool -> Element msg -> String -> String
textContent inline node content =
    case node of
        Vdom.Text value ->
            content ++ value

        Vdom.Fragment kids ->
            List.foldl (textContent True) content kids

        Vdom.Keyed _ wrapped ->
            textContent inline wrapped content

        Vdom.Memo _ view ->
            textContent inline (view ()) content

        Vdom.Raw _ _ _ _ ->
            content

        Vdom.Foreign _ ->
            content

        Vdom.Element namespace tag_ _ attributes kids ->
            if List.member tag_ withoutText then
                content

            else if not inline || namespace /= "" || List.member tag_ inlineTags || displayedInline attributes then
                List.foldl (textContent True) content kids

            else if tag_ == "br" then
                content ++ "\n"

            else
                content


displayedInline : List (Vdom.Attribute kind msg) -> Bool
displayedInline attributes =
    styles (Vdom.facts attributes).attrs
        |> List.any (\( property, value ) -> property == "display" && String.startsWith "inline" value)


{-| Elements whose content isn't text on the page.
-}
withoutText : List String
withoutText =
    [ "area", "base", "col", "embed", "hr", "img", "input", "link", "meta", "param", "script", "source", "style", "track", "wbr" ]


inlineTags : List String
inlineTags =
    [ "a", "abbr", "acronym", "b", "bdi", "bdo", "big", "button", "cite", "code", "data", "del", "dfn", "em", "i", "ins", "kbd", "label", "map", "mark", "object", "output", "q", "s", "samp", "small", "span", "strong", "sub", "sup", "time", "tt", "u", "var" ]



-- PRINTING


{-| A query written like a CSS selector, for test names and failure messages:

    Query.element (Query.tag "ul")
        |> Query.child (Query.tag "li" |> Query.and (Query.class "on"))
        |> Query.toReadableString
    --> "ul > li.on"

Text is written as `:contains("...")`, which isn't CSS, so the result isn't
always a selector a browser would take.

-}
toReadableString : Query -> String
toReadableString query =
    case query of
        FindElement selector ->
            selectorToString selector

        FindChild parent selector ->
            toReadableString parent ++ " > " ++ selectorToString selector

        FindDescendant parent selector ->
            toReadableString parent ++ " " ++ selectorToString selector


selectorToString : Selector -> String
selectorToString selector =
    flattenAll [ selector ]
        |> List.sortBy order
        |> List.map partToString
        |> String.concat


order : Selector -> ( Int, String )
order selector =
    case selector of
        Type namespace name ->
            ( 0, namespace ++ ":" ++ name )

        HasAttribute "id" value ->
            ( 1, value )

        HasClass name ->
            ( 2, name )

        HasAttribute name value ->
            ( 3, name ++ "=" ++ value )

        HasStyle name value ->
            ( 4, name ++ ":" ++ value )

        HasText content ->
            ( 5, content )

        All _ ->
            ( 6, "" )


partToString : Selector -> String
partToString selector =
    case selector of
        Type "" name ->
            name

        Type namespace name ->
            namespace ++ "|" ++ name

        HasAttribute "id" value ->
            "#" ++ value

        HasClass names ->
            String.words names
                |> List.map (\name -> "." ++ name)
                |> String.concat

        HasAttribute name "" ->
            "[" ++ name ++ "]"

        HasAttribute name value ->
            "[" ++ name ++ "=" ++ quote value ++ "]"

        HasStyle name "" ->
            "[style*=" ++ quote name ++ "]"

        HasStyle name value ->
            "[style*=" ++ quote (name ++ ": " ++ value) ++ "]"

        HasText content ->
            ":contains(" ++ quote content ++ ")"

        All _ ->
            ""


quote : String -> String
quote value =
    "\""
        ++ (value
                |> String.replace "\\" "\\\\"
                |> String.replace "\"" "\\\""
                |> String.replace "\n" "\\n"
           )
        ++ "\""
