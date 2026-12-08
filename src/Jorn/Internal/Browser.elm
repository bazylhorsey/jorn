module Jorn.Internal.Browser exposing (Memos, noMemos, propertiesProperty, rawHtmlProperty, toHtml)

{-| A view in the page, drawn with elm/virtual-dom, the virtual DOM that
elm/html draws with. A program in the page diffs and patches with it, so its
views never pass through `jorn.js` or its port. On a server, and for a server
component, views are diffed by `Jorn.Internal.Patch` and sent as patches
instead.

Elements, attributes and handlers keep the rules they have on the wire: tags
and attribute names that fail the checks of `Jorn.Element` and
`Jorn.Attribute` were never built, classes and styles add up, handler
attributes are dropped, URLs that run script are emptied, and so are
properties that set HTML.

-}

import Dict exposing (Dict)
import Jorn.Internal.Message exposing (Message(..), Timing)
import Jorn.Internal.Vdom as Vdom exposing (Attribute(..), Element(..), EventOptions)
import Json.Decode as Decode exposing (Decoder)
import Json.Encode as Encode
import VirtualDom


{-| What each memo drew last time, by its dependencies and its place in the
view. A memo found here with the same dependencies in the same place is the
same node as then, so elm/virtual-dom skips it without diffing it, and it
isn't built again.
-}
type alias Memos msg =
    Dict String (VirtualDom.Node (Message msg))


{-| The view as elm/virtual-dom nodes, and its memos for the next time.
Handlers give the runtime's own messages: a message for `update` now, or one
that a debounce or a throttle may hold back, known by where its element is
and the event's name. There's no `VirtualDom.map` or `lazy` at the root, or
anywhere a memo is, which would keep elm/virtual-dom from taking over a
page's HTML.
-}
toHtml : Bool -> Memos msg -> Element msg -> ( VirtualDom.Node (Message msg), Memos msg )
toHtml strict before element =
    let
        ( drawn, found ) =
            node { strict = strict, before = before } Root (Vdom.root element) []
    in
    ( drawn, Dict.fromList found )


{-| No memos yet.
-}
noMemos : Memos msg
noMemos =
    Dict.empty


{-| Whether handlers get only the fields they include, and the memos drawn
last time.
-}
type alias Context msg =
    { strict : Bool
    , before : Memos msg
    }


{-| Where an element is, from it up to the root: its place among its
siblings, or its key, so a keyed child keeps its place as its siblings move.
One value a step, so going down a level makes one.
-}
type Path
    = Root
    | At Int Path
    | Named String Path


{-| A path as a string. Memos and handlers with a debounce or a throttle use
it.
-}
place : Path -> String
place path =
    placeHelp path ""


placeHelp : Path -> String -> String
placeHelp path acc =
    case path of
        Root ->
            acc

        At index up ->
            placeHelp up (acc ++ "/" ++ String.fromInt index)

        Named key up ->
            placeHelp up (acc ++ "/" ++ String.fromInt (String.length key) ++ ":" ++ key)


type alias Found msg =
    List ( String, VirtualDom.Node (Message msg) )


node : Context msg -> Path -> Element msg -> Found msg -> ( VirtualDom.Node (Message msg), Found msg )
node context path element found =
    case element of
        Element namespace tag _ attributes children ->
            parent context path namespace tag (facts context path namespace tag attributes) (Vdom.flatten children) found

        Text content ->
            ( VirtualDom.text content, found )

        Keyed _ wrapped ->
            node context path wrapped found

        Memo key view ->
            let
                id =
                    key ++ "@" ++ place path
            in
            case Dict.get id context.before of
                Just kept ->
                    ( kept, ( id, kept ) :: found )

                Nothing ->
                    let
                        ( built, inner ) =
                            node context path (Vdom.root (view ())) found
                    in
                    ( built, ( id, built ) :: inner )

        Raw namespace tag attributes content ->
            ( make namespace tag (facts context path namespace tag attributes ++ [ VirtualDom.property rawHtmlProperty (Encode.string content) ]) [], found )

        Fragment _ ->
            node context path (Vdom.root element) found

        -- elm/html's own nodes, drawn as they are. Their handlers give the
        -- app's messages, which go to `update` like a handler's.
        Foreign html ->
            ( VirtualDom.map Fired html, found )


{-| The property `jorn.js` sets an element's properties with, all together,
so that one an element won't take, like a read-only one, is reported and
skipped, as the patcher does, instead of stopping the drawing. It also puts
back a field's value or checked state that `update` turned down, and sets a
removed property back to its default.
-}
propertiesProperty : String
propertiesProperty =
    "jornProperties"


{-| The property `jorn.js` sets an element's inner HTML with, since
elm/virtual-dom won't set `innerHTML`. The page only defines it where raw
HTML is allowed.
-}
rawHtmlProperty : String
rawHtmlProperty =
    "jornRawHtml"


parent : Context msg -> Path -> String -> String -> List (VirtualDom.Attribute (Message msg)) -> List (Element msg) -> Found msg -> ( VirtualDom.Node (Message msg), Found msg )
parent context path namespace tag attributes children found =
    if List.any isKeyed children then
        let
            ( keyed, foundKeyed ) =
                drawKeyed context path 0 children found []
        in
        ( if String.isEmpty namespace then
            keyedHtmlNode tag attributes keyed

          else
            VirtualDom.keyedNodeNS namespace tag attributes keyed
        , foundKeyed
        )

    else
        let
            ( nodes, foundNodes ) =
                drawChildren context path 0 children found []
        in
        ( make namespace tag attributes nodes, foundNodes )


{-| Children in order, and the memos found in them. These loops are
top-level functions, so drawing a view makes no closures.
-}
drawChildren : Context msg -> Path -> Int -> List (Element msg) -> Found msg -> List (VirtualDom.Node (Message msg)) -> ( List (VirtualDom.Node (Message msg)), Found msg )
drawChildren context path index children found nodes =
    case children of
        [] ->
            ( List.reverse nodes, found )

        (Text content) :: rest ->
            -- Most children are text, which needs neither a path nor memos.
            drawChildren context path (index + 1) rest found (VirtualDom.text content :: nodes)

        child :: rest ->
            let
                ( drawn, next ) =
                    node context (At index path) child found
            in
            drawChildren context path (index + 1) rest next (drawn :: nodes)


{-| Children with their keys, as `Vdom.rawKeys` gives them: a child without
one gets a key no other can have, from how many came before it without one.
-}
drawKeyed : Context msg -> Path -> Int -> List (Element msg) -> Found msg -> List ( String, VirtualDom.Node (Message msg) ) -> ( List ( String, VirtualDom.Node (Message msg) ), Found msg )
drawKeyed context path unkeyed children found nodes =
    case children of
        [] ->
            ( List.reverse nodes, found )

        (Keyed key wrapped) :: rest ->
            let
                ( drawn, next ) =
                    node context (Named key path) (Vdom.unkey wrapped) found
            in
            drawKeyed context path unkeyed rest next (( key, drawn ) :: nodes)

        child :: rest ->
            let
                key =
                    "\u{0000}" ++ String.fromInt unkeyed

                ( drawn, next ) =
                    node context (Named key path) child found
            in
            drawKeyed context path (unkeyed + 1) rest next (( key, drawn ) :: nodes)


make : String -> String -> List (VirtualDom.Attribute (Message msg)) -> List (VirtualDom.Node (Message msg)) -> VirtualDom.Node (Message msg)
make namespace tag attributes children =
    if String.isEmpty namespace then
        htmlNode tag attributes children

    else
        VirtualDom.nodeNS namespace tag attributes children


{-| `VirtualDom.node tag` makes a function for the tag each time it's
called, as elm/html does once for each of its elements. Making those once,
for the elements views have most, saves making one for each element drawn.
-}
htmlNode : String -> List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
htmlNode tag =
    case tag of
        "a" ->
            aNode

        "abbr" ->
            abbrNode

        "address" ->
            addressNode

        "article" ->
            articleNode

        "aside" ->
            asideNode

        "audio" ->
            audioNode

        "b" ->
            bNode

        "blockquote" ->
            blockquoteNode

        "body" ->
            bodyNode

        "br" ->
            brNode

        "button" ->
            buttonNode

        "canvas" ->
            canvasNode

        "caption" ->
            captionNode

        "code" ->
            codeNode

        "col" ->
            colNode

        "colgroup" ->
            colgroupNode

        "dd" ->
            ddNode

        "del" ->
            delNode

        "details" ->
            detailsNode

        "dialog" ->
            dialogNode

        "div" ->
            divNode

        "dl" ->
            dlNode

        "dt" ->
            dtNode

        "em" ->
            emNode

        "fieldset" ->
            fieldsetNode

        "figcaption" ->
            figcaptionNode

        "figure" ->
            figureNode

        "footer" ->
            footerNode

        "form" ->
            formNode

        "h1" ->
            h1Node

        "h2" ->
            h2Node

        "h3" ->
            h3Node

        "h4" ->
            h4Node

        "h5" ->
            h5Node

        "h6" ->
            h6Node

        "header" ->
            headerNode

        "hr" ->
            hrNode

        "i" ->
            iNode

        "iframe" ->
            iframeNode

        "img" ->
            imgNode

        "input" ->
            inputNode

        "ins" ->
            insNode

        "kbd" ->
            kbdNode

        "label" ->
            labelNode

        "legend" ->
            legendNode

        "li" ->
            liNode

        "main" ->
            mainNode

        "mark" ->
            markNode

        "nav" ->
            navNode

        "ol" ->
            olNode

        "optgroup" ->
            optgroupNode

        "option" ->
            optionNode

        "output" ->
            outputNode

        "p" ->
            pNode

        "picture" ->
            pictureNode

        "pre" ->
            preNode

        "progress" ->
            progressNode

        "q" ->
            qNode

        "s" ->
            sNode

        "section" ->
            sectionNode

        "select" ->
            selectNode

        "small" ->
            smallNode

        "source" ->
            sourceNode

        "span" ->
            spanNode

        "strong" ->
            strongNode

        "sub" ->
            subNode

        "summary" ->
            summaryNode

        "sup" ->
            supNode

        "table" ->
            tableNode

        "tbody" ->
            tbodyNode

        "td" ->
            tdNode

        "textarea" ->
            textareaNode

        "tfoot" ->
            tfootNode

        "th" ->
            thNode

        "thead" ->
            theadNode

        "time" ->
            timeNode

        "tr" ->
            trNode

        "u" ->
            uNode

        "ul" ->
            ulNode

        "video" ->
            videoNode

        _ ->
            VirtualDom.node tag


keyedHtmlNode : String -> List (VirtualDom.Attribute msg) -> List ( String, VirtualDom.Node msg ) -> VirtualDom.Node msg
keyedHtmlNode tag =
    case tag of
        "div" ->
            keyedDivNode

        "ol" ->
            keyedOlNode

        "section" ->
            keyedSectionNode

        "table" ->
            keyedTableNode

        "tbody" ->
            keyedTbodyNode

        "ul" ->
            keyedUlNode

        _ ->
            VirtualDom.keyedNode tag


aNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
aNode =
    VirtualDom.node "a"


abbrNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
abbrNode =
    VirtualDom.node "abbr"


addressNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
addressNode =
    VirtualDom.node "address"


articleNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
articleNode =
    VirtualDom.node "article"


asideNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
asideNode =
    VirtualDom.node "aside"


audioNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
audioNode =
    VirtualDom.node "audio"


bNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
bNode =
    VirtualDom.node "b"


blockquoteNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
blockquoteNode =
    VirtualDom.node "blockquote"


bodyNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
bodyNode =
    VirtualDom.node "body"


brNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
brNode =
    VirtualDom.node "br"


buttonNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
buttonNode =
    VirtualDom.node "button"


canvasNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
canvasNode =
    VirtualDom.node "canvas"


captionNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
captionNode =
    VirtualDom.node "caption"


codeNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
codeNode =
    VirtualDom.node "code"


colNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
colNode =
    VirtualDom.node "col"


colgroupNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
colgroupNode =
    VirtualDom.node "colgroup"


ddNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
ddNode =
    VirtualDom.node "dd"


delNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
delNode =
    VirtualDom.node "del"


detailsNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
detailsNode =
    VirtualDom.node "details"


dialogNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
dialogNode =
    VirtualDom.node "dialog"


divNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
divNode =
    VirtualDom.node "div"


dlNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
dlNode =
    VirtualDom.node "dl"


dtNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
dtNode =
    VirtualDom.node "dt"


emNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
emNode =
    VirtualDom.node "em"


fieldsetNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
fieldsetNode =
    VirtualDom.node "fieldset"


figcaptionNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
figcaptionNode =
    VirtualDom.node "figcaption"


figureNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
figureNode =
    VirtualDom.node "figure"


footerNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
footerNode =
    VirtualDom.node "footer"


formNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
formNode =
    VirtualDom.node "form"


h1Node : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
h1Node =
    VirtualDom.node "h1"


h2Node : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
h2Node =
    VirtualDom.node "h2"


h3Node : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
h3Node =
    VirtualDom.node "h3"


h4Node : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
h4Node =
    VirtualDom.node "h4"


h5Node : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
h5Node =
    VirtualDom.node "h5"


h6Node : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
h6Node =
    VirtualDom.node "h6"


headerNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
headerNode =
    VirtualDom.node "header"


hrNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
hrNode =
    VirtualDom.node "hr"


iNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
iNode =
    VirtualDom.node "i"


iframeNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
iframeNode =
    VirtualDom.node "iframe"


imgNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
imgNode =
    VirtualDom.node "img"


inputNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
inputNode =
    VirtualDom.node "input"


insNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
insNode =
    VirtualDom.node "ins"


kbdNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
kbdNode =
    VirtualDom.node "kbd"


labelNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
labelNode =
    VirtualDom.node "label"


legendNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
legendNode =
    VirtualDom.node "legend"


liNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
liNode =
    VirtualDom.node "li"


mainNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
mainNode =
    VirtualDom.node "main"


markNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
markNode =
    VirtualDom.node "mark"


navNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
navNode =
    VirtualDom.node "nav"


olNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
olNode =
    VirtualDom.node "ol"


optgroupNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
optgroupNode =
    VirtualDom.node "optgroup"


optionNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
optionNode =
    VirtualDom.node "option"


outputNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
outputNode =
    VirtualDom.node "output"


pNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
pNode =
    VirtualDom.node "p"


pictureNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
pictureNode =
    VirtualDom.node "picture"


preNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
preNode =
    VirtualDom.node "pre"


progressNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
progressNode =
    VirtualDom.node "progress"


qNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
qNode =
    VirtualDom.node "q"


sNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
sNode =
    VirtualDom.node "s"


sectionNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
sectionNode =
    VirtualDom.node "section"


selectNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
selectNode =
    VirtualDom.node "select"


smallNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
smallNode =
    VirtualDom.node "small"


sourceNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
sourceNode =
    VirtualDom.node "source"


spanNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
spanNode =
    VirtualDom.node "span"


strongNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
strongNode =
    VirtualDom.node "strong"


subNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
subNode =
    VirtualDom.node "sub"


summaryNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
summaryNode =
    VirtualDom.node "summary"


supNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
supNode =
    VirtualDom.node "sup"


tableNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
tableNode =
    VirtualDom.node "table"


tbodyNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
tbodyNode =
    VirtualDom.node "tbody"


tdNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
tdNode =
    VirtualDom.node "td"


textareaNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
textareaNode =
    VirtualDom.node "textarea"


tfootNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
tfootNode =
    VirtualDom.node "tfoot"


thNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
thNode =
    VirtualDom.node "th"


theadNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
theadNode =
    VirtualDom.node "thead"


timeNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
timeNode =
    VirtualDom.node "time"


trNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
trNode =
    VirtualDom.node "tr"


uNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
uNode =
    VirtualDom.node "u"


ulNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
ulNode =
    VirtualDom.node "ul"


videoNode : List (VirtualDom.Attribute msg) -> List (VirtualDom.Node msg) -> VirtualDom.Node msg
videoNode =
    VirtualDom.node "video"


keyedDivNode : List (VirtualDom.Attribute msg) -> List ( String, VirtualDom.Node msg ) -> VirtualDom.Node msg
keyedDivNode =
    VirtualDom.keyedNode "div"


keyedOlNode : List (VirtualDom.Attribute msg) -> List ( String, VirtualDom.Node msg ) -> VirtualDom.Node msg
keyedOlNode =
    VirtualDom.keyedNode "ol"


keyedSectionNode : List (VirtualDom.Attribute msg) -> List ( String, VirtualDom.Node msg ) -> VirtualDom.Node msg
keyedSectionNode =
    VirtualDom.keyedNode "section"


keyedTableNode : List (VirtualDom.Attribute msg) -> List ( String, VirtualDom.Node msg ) -> VirtualDom.Node msg
keyedTableNode =
    VirtualDom.keyedNode "table"


keyedTbodyNode : List (VirtualDom.Attribute msg) -> List ( String, VirtualDom.Node msg ) -> VirtualDom.Node msg
keyedTbodyNode =
    VirtualDom.keyedNode "tbody"


keyedUlNode : List (VirtualDom.Attribute msg) -> List ( String, VirtualDom.Node msg ) -> VirtualDom.Node msg
keyedUlNode =
    VirtualDom.keyedNode "ul"


isKeyed : Element msg -> Bool
isKeyed element =
    case element of
        Keyed _ _ ->
            True

        _ ->
            False



-- FACTS


{-| An element's attributes, properties and handlers. `class` and `style`
add up across the list, as they do on the wire, and go in one piece. A later
attribute, property or handler of the same name wins, as elm/virtual-dom
does, since they stay in order.

`value`, `checked` and `selected` are attributes, so they show in HTML
written on a server, but once someone has typed or clicked, only the
property says what a field shows. So on the fields they belong to, they're
set as properties too, as the patcher in `jorn.js` does.

Views have many elements with few attributes, so this goes through them once,
with nothing built but the list it returns.

-}
facts : Context msg -> Path -> String -> String -> List (Attribute kind msg) -> List (VirtualDom.Attribute (Message msg))
facts context path namespace tag attributes =
    case attributes of
        [] ->
            []

        _ ->
            gather context path (live namespace tag) attributes "" "" [] []


gather : Context msg -> Path -> Live -> List (Attribute kind msg) -> String -> String -> List ( String, Encode.Value ) -> List (VirtualDom.Attribute (Message msg)) -> List (VirtualDom.Attribute (Message msg))
gather context path fields attributes class style props acc =
    case attributes of
        [] ->
            let
                withProps =
                    if List.isEmpty props then
                        acc

                    else
                        VirtualDom.property propertiesProperty (Encode.object (List.reverse props)) :: acc

                withStyle =
                    if String.isEmpty style then
                        withProps

                    else
                        VirtualDom.attribute "style" style :: withProps

                withClass =
                    if String.isEmpty class then
                        withStyle

                    else
                        VirtualDom.attribute "class" class :: withStyle
            in
            List.reverse withClass

        attribute :: rest ->
            case attribute of
                Attr "class" value ->
                    gather context path fields rest (join " " class value) style props acc

                Attr "style" value ->
                    gather context path fields rest class (join "; " style value) props acc

                Attr name value ->
                    if Vdom.isHandlerName name then
                        gather context path fields rest class style props acc

                    else
                        gather context path fields rest class style (fieldProps fields name value props) (VirtualDom.attribute name (Vdom.safeAttribute name value) :: acc)

                Prop name value ->
                    if name == "innerHTML" || name == "outerHTML" then
                        gather context path fields rest class style props acc

                    else
                        gather context path fields rest class style (( name, Vdom.safeProperty name value ) :: props) acc

                On name decoder ->
                    gather context path fields rest class style props (listener context path name Vdom.defaultOptions decoder :: acc)

                Options _ _ ->
                    case Vdom.splitOptions attribute of
                        ( options, On name decoder ) ->
                            gather context path fields rest class style props (listener context path name options decoder :: acc)

                        ( _, bare ) ->
                            gather context path fields (bare :: rest) class style props acc

                NoAttribute ->
                    gather context path fields rest class style props acc


{-| A field's `value`, `checked` or `selected` as a property too.
-}
fieldProps : Live -> String -> String -> List ( String, Encode.Value ) -> List ( String, Encode.Value )
fieldProps fields name value props =
    case name of
        "value" ->
            if fields.value then
                ( "value", Encode.string value ) :: props

            else
                props

        "checked" ->
            if fields.checked then
                ( "checked", Encode.bool True ) :: props

            else
                props

        "selected" ->
            if fields.selected then
                ( "selected", Encode.bool True ) :: props

            else
                props

        _ ->
            props


{-| Which of `value`, `checked` and `selected` an element has as a live
property.
-}
type alias Live =
    { value : Bool, checked : Bool, selected : Bool }


live : String -> String -> Live
live namespace tag =
    if String.isEmpty namespace then
        case tag of
            "input" ->
                { value = True, checked = True, selected = False }

            "textarea" ->
                { value = True, checked = False, selected = False }

            "select" ->
                { value = True, checked = False, selected = False }

            "option" ->
                { value = False, checked = False, selected = True }

            _ ->
                none

    else
        none


none : Live
none =
    { value = False, checked = False, selected = False }


join : String -> String -> String -> String
join separator previous value =
    if String.isEmpty value then
        previous

    else if String.isEmpty previous then
        value

    else
        previous ++ separator ++ value



-- HANDLERS


{-| A handler. With `strict`, its decoder gets only the fields its
`include` names, as it would on a server.
-}
listener : Context msg -> Path -> String -> EventOptions -> Decoder (Vdom.Handler msg) -> VirtualDom.Attribute (Message msg)
listener context path name options decoder =
    let
        given =
            if context.strict then
                included options.include decoder

            else
                decoder

        handled =
            if options.debounce > 0 || options.throttle > 0 then
                Decode.map
                    (heldBy (place path ++ " " ++ name)
                        { debounce = options.debounce, throttle = options.throttle }
                        options
                    )
                    given

            else
                withOptions options given
    in
    VirtualDom.on name
        (VirtualDom.Custom
            (if context.strict then
                -- Said out loud, as a server would.
                Decode.oneOf [ handled, Decode.map (failed name) (failure given) ]

             else
                handled
            )
        )


failure : Decoder a -> Decoder String
failure decoder =
    Decode.value
        |> Decode.andThen
            (\event ->
                case Decode.decodeValue decoder event of
                    Ok _ ->
                        Decode.fail "decoded"

                    Err error ->
                        Decode.succeed (Decode.errorToString error)
            )


failed : String -> String -> Custom (Message msg)
failed name error =
    { message = Failed ("The \"" ++ name ++ "\" handler failed to decode: " ++ error)
    , stopPropagation = False
    , preventDefault = False
    }


heldBy : String -> Timing -> EventOptions -> Vdom.Handler msg -> Custom (Message msg)
heldBy key timing options answer =
    { message = Held key timing answer.message
    , stopPropagation = answer.stopPropagation || options.stopPropagation
    , preventDefault = answer.preventDefault || options.preventDefault
    }


{-| Decode the event with only the fields at these dotted paths, the way
`jorn.js` sends them from the page to a server.
-}
included : List String -> Decoder a -> Decoder a
included paths decoder =
    Decode.value
        |> Decode.andThen
            (\event ->
                case Decode.decodeValue decoder (pick (List.map (String.split ".") paths) event) of
                    Ok decoded ->
                        Decode.succeed decoded

                    Err problem ->
                        Decode.fail (Decode.errorToString problem)
            )


pick : List (List String) -> Decode.Value -> Decode.Value
pick paths value =
    let
        firsts =
            List.foldr
                (\path acc ->
                    case path of
                        first :: _ ->
                            if List.member first acc then
                                acc

                            else
                                first :: acc

                        [] ->
                            acc
                )
                []
                paths
    in
    Encode.object
        (List.filterMap
            (\field ->
                let
                    rests =
                        List.filterMap
                            (\path ->
                                case path of
                                    first :: rest ->
                                        if first == field then
                                            Just rest

                                        else
                                            Nothing

                                    [] ->
                                        Nothing
                            )
                            paths
                in
                case Decode.decodeValue (Decode.field field Decode.value) value of
                    Ok inner ->
                        if List.member [] rests then
                            Just ( field, inner )

                        else
                            Just ( field, pick rests inner )

                    Err _ ->
                        Nothing
            )
            firsts
        )


type alias Custom msg =
    { message : msg, stopPropagation : Bool, preventDefault : Bool }


{-| The functions handlers are mapped with are top-level ones, never made
anew in a view, so elm/virtual-dom can tell a handler is unchanged and leave
its listener alone.
-}
withOptions : EventOptions -> Decoder (Vdom.Handler msg) -> Decoder (Custom (Message msg))
withOptions options decoder =
    case ( options.preventDefault, options.stopPropagation ) of
        ( False, False ) ->
            Decode.map plain decoder

        ( True, False ) ->
            Decode.map preventing decoder

        ( False, True ) ->
            Decode.map stopping decoder

        ( True, True ) ->
            Decode.map preventingAndStopping decoder


plain : Vdom.Handler msg -> Custom (Message msg)
plain answer =
    { message = Fired answer.message, stopPropagation = answer.stopPropagation, preventDefault = answer.preventDefault }


preventing : Vdom.Handler msg -> Custom (Message msg)
preventing answer =
    { message = Fired answer.message, stopPropagation = answer.stopPropagation, preventDefault = True }


stopping : Vdom.Handler msg -> Custom (Message msg)
stopping answer =
    { message = Fired answer.message, stopPropagation = True, preventDefault = answer.preventDefault }


preventingAndStopping : Vdom.Handler msg -> Custom (Message msg)
preventingAndStopping answer =
    { message = Fired answer.message, stopPropagation = True, preventDefault = True }
