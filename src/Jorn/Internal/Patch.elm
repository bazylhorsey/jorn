module Jorn.Internal.Patch exposing (Patch(..), Path, diff, diffKeeping, encode, encodePatch)

{-| The diff runs identically on the server and in the browser, which is the
point: one rendering path, one protocol, one client patcher.

Ordering guarantee: patches are emitted so that applying them strictly in
order is always valid. Child patches only touch indices below
`min oldLength newLength`, and an element's `append` or `truncate` comes after
every patch aimed at its existing children.

Keyed children are the exception to that order: their `remove`, `move` and
`insert` patches come first, each index valid at the moment it's applied, and
the patches for the children themselves follow, at their final positions.

Memos are where the diff saves work. Two memos in the same place with the same
dependencies are neither built nor compared. Otherwise a memo is built and
diffed like any other subtree, and what it built is kept (see `diffKeeping`).

-}

import Array exposing (Array)
import Bitwise
import Dict exposing (Dict)
import Jorn.Internal.Vdom as Vdom exposing (Element(..), EventOptions, Node)
import Json.Encode as Encode exposing (Value)


{-| Child indices from the root. The root itself is `[]`.
-}
type alias Path =
    List Int


type Patch
    = Replace Path Node
    | SetText Path String
    | SetHtml Path String
    | SetAttribute Path String String
    | RemoveAttribute Path String
    | SetProperty Path String Value
    | RemoveProperty Path String
    | SetEvent Path String EventOptions
    | RemoveEvent Path String
    | Append Path (List Node)
    | Truncate Path Int
    | Insert Path Int Node
    | Move Path Int Int
    | Remove Path Int


diff : Element msg -> Element msg -> List Patch
diff old new =
    Tuple.first (diffKeeping old new)


{-| The patches, and the new tree with every memo it had to build kept in it
(see `Vdom.build`), along with the memos it skipped, which keep what they built
before. The runtime diffs against that next time and routes events through
it, so no memo is built twice for the same dependencies.
-}
diffKeeping : Element msg -> Element msg -> ( List Patch, Element msg )
diffKeeping old new =
    let
        newRoot =
            Vdom.root new

        ( patches, kept ) =
            diffHelp [] (Vdom.root old) newRoot []
    in
    ( List.reverse patches, Maybe.withDefault newRoot kept )


{-| `reversedPath` and the accumulator are both built backwards for cheap
consing; each is reversed exactly once. Neither tree is a fragment here: the
root has been resolved and children are flattened before they're compared.

Alongside the patches comes the new tree with its memos kept, or `Nothing`
when there were no memos in it and it stays as it is.

-}
diffHelp : List Int -> Element msg -> Element msg -> List Patch -> ( List Patch, Maybe (Element msg) )
diffHelp reversedPath old new acc =
    case ( old, new ) of
        ( Memo oldKey oldView, Memo newKey newView ) ->
            if oldKey == newKey then
                ( acc, Just old )

            else
                diffMemo reversedPath (Vdom.root (oldView ())) newKey newView acc

        ( Memo _ oldView, _ ) ->
            diffHelp reversedPath (Vdom.root (oldView ())) new acc

        ( _, Memo newKey newView ) ->
            diffMemo reversedPath old newKey newView acc

        ( Text a, Text b ) ->
            if a == b then
                ( acc, Nothing )

            else
                ( SetText (List.reverse reversedPath) b :: acc, Nothing )

        ( Element oldNs oldTag _ oldAttrs oldKids, Element newNs newTag newClosing newAttrs newKids ) ->
            if oldNs == newNs && oldTag == newTag then
                let
                    withFacts =
                        -- Most attributes are the same as last time, and
                        -- comparing them one by one is much cheaper than working
                        -- out what each list sets.
                        if sameAttributes oldAttrs newAttrs then
                            acc

                        else
                            diffFacts (List.reverse reversedPath) (Vdom.facts oldAttrs) (Vdom.facts newAttrs) acc

                    ( patches, kids ) =
                        diffList reversedPath (Vdom.flatten oldKids) (Vdom.flatten newKids) withFacts
                in
                ( patches, Maybe.map (Element newNs newTag newClosing newAttrs) kids )

            else
                replace reversedPath new acc

        ( Raw oldNs oldTag oldAttrs oldHtml, Raw newNs newTag newAttrs newHtml ) ->
            if oldNs == newNs && oldTag == newTag then
                let
                    path =
                        List.reverse reversedPath

                    withFacts =
                        if sameAttributes oldAttrs newAttrs then
                            acc

                        else
                            diffFacts path (Vdom.facts oldAttrs) (Vdom.facts newAttrs) acc
                in
                if oldHtml == newHtml then
                    ( withFacts, Nothing )

                else
                    ( SetHtml path newHtml :: withFacts, Nothing )

            else
                replace reversedPath new acc

        _ ->
            replace reversedPath new acc


{-| Build a memo whose dependencies changed, or that wasn't there before, and
diff what it builds against what was there.
-}
diffMemo : List Int -> Element msg -> String -> (() -> Element msg) -> List Patch -> ( List Patch, Maybe (Element msg) )
diffMemo reversedPath old key view acc =
    let
        built =
            Vdom.root (view ())

        ( patches, kept ) =
            diffHelp reversedPath old built acc

        content =
            Maybe.withDefault built kept
    in
    ( patches, Just (Memo key (\() -> content)) )


replace : List Int -> Element msg -> List Patch -> ( List Patch, Maybe (Element msg) )
replace reversedPath new acc =
    let
        kept =
            Vdom.build new
    in
    ( Replace (List.reverse reversedPath) (Vdom.toNode (Maybe.withDefault new kept)) :: acc, kept )


{-| The patches for a list of children, and the children with what was kept of
them (see `keepChildren`).
-}
diffList : List Int -> List (Element msg) -> List (Element msg) -> List Patch -> ( List Patch, Maybe (List (Element msg)) )
diffList reversedPath olds news acc =
    let
        ( patches, kept ) =
            if List.any isKeyed olds || List.any isKeyed news then
                diffKeyed reversedPath olds news acc

            else
                diffChildren reversedPath 0 olds news ( acc, [] )
    in
    ( patches, keepChildren kept news )


isKeyed : Element msg -> Bool
isKeyed html =
    case html of
        Keyed _ _ ->
            True

        _ ->
            False


{-| What was kept of the children at some positions, put in their places under
their keys, or `Nothing` if nothing was kept and the children stay as they are.
-}
keepChildren : List ( Int, Element msg ) -> List (Element msg) -> Maybe (List (Element msg))
keepChildren kept children =
    if List.isEmpty kept then
        Nothing

    else
        let
            byPosition =
                Dict.fromList kept
        in
        Just
            (List.indexedMap
                (\index child ->
                    case ( Dict.get index byPosition, child ) of
                        ( Just replacement, Keyed key _ ) ->
                            Keyed key replacement

                        ( Just replacement, _ ) ->
                            replacement

                        ( Nothing, _ ) ->
                            child
                )
                children
            )


keep : Int -> Maybe (Element msg) -> List ( Int, Element msg ) -> List ( Int, Element msg )
keep index child kept =
    case child of
        Just c ->
            ( index, c ) :: kept

        Nothing ->
            kept


diffChildren : List Int -> Int -> List (Element msg) -> List (Element msg) -> ( List Patch, List ( Int, Element msg ) ) -> ( List Patch, List ( Int, Element msg ) )
diffChildren reversedPath index olds news ( acc, kept ) =
    case ( olds, news ) of
        ( o :: os, n :: ns ) ->
            let
                ( patches, child ) =
                    diffHelp (index :: reversedPath) o n acc
            in
            diffChildren reversedPath (index + 1) os ns ( patches, keep index child kept )

        ( [], [] ) ->
            ( acc, kept )

        ( [], _ ) ->
            let
                ( nodes, built ) =
                    buildNodes index news kept
            in
            ( Append (List.reverse reversedPath) nodes :: acc, built )

        ( _, [] ) ->
            ( Truncate (List.reverse reversedPath) index :: acc, kept )


{-| The nodes for new children, starting at `first`, keeping their memos.
-}
buildNodes : Int -> List (Element msg) -> List ( Int, Element msg ) -> ( List Node, List ( Int, Element msg ) )
buildNodes first children kept =
    let
        ( _, nodes, keptAll ) =
            List.foldl
                (\child ( index, acc, k ) ->
                    let
                        built =
                            Vdom.build child
                    in
                    ( index + 1, Vdom.toNode (Maybe.withDefault child built) :: acc, keep index built k )
                )
                ( first, [], kept )
                children
    in
    ( List.reverse nodes, keptAll )



-- KEYED CHILDREN


{-| Match children by key instead of by position, and move DOM nodes rather
than rewrite them.

The children at the start and at the end whose keys are the same as before,
in the same order, stay where they are, so most changes only touch what's
between them: an append is one `append`, removing the last children one
`truncate`, and adding or removing a few children takes a patch for each.

When the children between have been rearranged, three passes put them in
order. First, remove the children whose key is gone, last first so each index
is still valid when it's used. Then put the rest in order, working from the
end of the new list: a child that is new is inserted before the one that
follows it, and a child that has moved is moved there. The children that form
the longest run already in the right relative order never move, which keeps
the moves to a minimum.

Finally, each child that was there before is diffed against its old self, at
its final position.

-}
diffKeyed : List Int -> List (Element msg) -> List (Element msg) -> List Patch -> ( List Patch, List ( Int, Element msg ) )
diffKeyed reversedPath olds news acc =
    let
        path =
            List.reverse reversedPath

        oldKeys =
            Vdom.rawKeys olds

        newKeys =
            Vdom.rawKeys news

        ( reversedPrefix, oldRest, newRest ) =
            case sameKeys oldKeys newKeys [] of
                ( _, _ :: _, _ :: _ ) ->
                    -- Both lists go on after the start they share. Keys that
                    -- repeat need their numbers from here on, so they match
                    -- in order.
                    sameKeys (Vdom.distinct oldKeys) (Vdom.distinct newKeys) []

                same ->
                    same

        prefix =
            List.reverse reversedPrefix

        start =
            List.length prefix

        ( suffix, oldMiddle, newMiddle ) =
            case ( oldRest, newRest ) of
                ( _ :: _, _ :: _ ) ->
                    let
                        ( pairs, oldBackwards, newBackwards ) =
                            sameKeys (List.reverse oldRest) (List.reverse newRest) []
                    in
                    ( pairs, List.reverse oldBackwards, List.reverse newBackwards )

                _ ->
                    ( [], oldRest, newRest )

        atEnd =
            List.isEmpty suffix

        ( patches, built, stayed ) =
            case ( oldMiddle, newMiddle ) of
                ( [], [] ) ->
                    ( acc, [], [] )

                ( [], _ ) ->
                    arrive path start atEnd newMiddle acc

                ( _, [] ) ->
                    ( leave path start atEnd (List.length oldMiddle) acc, [], [] )

                _ ->
                    reorder path start atEnd oldMiddle newMiddle acc

        ( afterPrefix, keptPrefix ) =
            diffPairs reversedPath 0 prefix ( patches, built )

        ( afterMiddle, keptMiddle ) =
            List.foldl
                (\( index, old, new ) ( a, k ) ->
                    let
                        ( p, child ) =
                            diffHelp (index :: reversedPath) old new a
                    in
                    ( p, keep index child k )
                )
                ( afterPrefix, keptPrefix )
                stayed
    in
    diffPairs reversedPath (start + List.length newMiddle) suffix ( afterMiddle, keptMiddle )


{-| Walk two lists of keyed children while their keys agree. The pairs come
back last first, followed by what's left of each list.
-}
sameKeys :
    List ( String, Element msg )
    -> List ( String, Element msg )
    -> List ( Element msg, Element msg )
    -> ( List ( Element msg, Element msg ), List ( String, Element msg ), List ( String, Element msg ) )
sameKeys olds news acc =
    case olds of
        ( oldKey, old ) :: oldRest ->
            case news of
                ( newKey, new ) :: newRest ->
                    if oldKey == newKey then
                        sameKeys oldRest newRest (( old, new ) :: acc)

                    else
                        ( acc, olds, news )

                [] ->
                    ( acc, olds, news )

        [] ->
            ( acc, olds, news )


{-| Diff children that stayed in their places, from `index` on.
-}
diffPairs : List Int -> Int -> List ( Element msg, Element msg ) -> ( List Patch, List ( Int, Element msg ) ) -> ( List Patch, List ( Int, Element msg ) )
diffPairs reversedPath index pairs ( acc, kept ) =
    case pairs of
        ( old, new ) :: rest ->
            let
                ( patches, child ) =
                    diffHelp (index :: reversedPath) old new acc
            in
            diffPairs reversedPath (index + 1) rest ( patches, keep index child kept )

        [] ->
            ( acc, kept )


{-| Only new children between the ends, from `start` on: one `append` when
they go at the end, or an `insert` each. What each built is kept at its final
position.
-}
arrive : Path -> Int -> Bool -> List ( String, Element msg ) -> List Patch -> ( List Patch, List ( Int, Element msg ), List ( Int, Element msg, Element msg ) )
arrive path start atEnd news acc =
    if atEnd then
        let
            ( nodes, built ) =
                buildNodes start (List.map Tuple.second news) []
        in
        ( Append path nodes :: acc, built, [] )

    else
        let
            ( _, patches, built ) =
                List.foldl
                    (\( _, new ) ( index, a, k ) ->
                        let
                            kept =
                                Vdom.build new
                        in
                        ( index + 1, Insert path index (Vdom.toNode (Maybe.withDefault new kept)) :: a, keep index kept k )
                    )
                    ( start, acc, [] )
                    news
        in
        ( patches, built, [] )


{-| Only children gone between the ends, `count` of them from `start` on: one
`truncate` when they were at the end, or a `remove` each, last first.
-}
leave : Path -> Int -> Bool -> Int -> List Patch -> List Patch
leave path start atEnd count acc =
    if atEnd then
        Truncate path start :: acc

    else
        List.foldr (\index a -> Remove path index :: a) acc (List.range start (start + count - 1))


{-| Put the children between the ends in order, from `start` on, when some of
them were there before. Along with the patches come what the new children
built, at their final positions, and the children that were there before, at
their final positions, to diff.

Old and new children are matched by sorting both by key and walking the two
lists together, which takes far less work than building dictionaries.

-}
reorder :
    Path
    -> Int
    -> Bool
    -> List ( String, Element msg )
    -> List ( String, Element msg )
    -> List Patch
    -> ( List Patch, List ( Int, Element msg ), List ( Int, Element msg, Element msg ) )
reorder path start atEnd olds news acc =
    let
        ( matched, removed ) =
            match
                (List.sortBy Tuple.first (List.indexedMap (\index ( key, old ) -> ( key, ( index, old ) )) olds))
                (List.sortBy Tuple.first (List.indexedMap (\index ( key, _ ) -> ( key, index )) news))
                []
                []
    in
    if List.isEmpty matched && atEnd then
        -- None of them stays: clear the end and add the new ones in one go.
        arrive path start True news (Truncate path start :: acc)

    else
        let
            gone =
                List.sort removed

            -- The children that were there before, in the new order.
            staying =
                List.sortBy Tuple.first matched

            children =
                describe 0 news staying (longestIncreasing (List.map (Tuple.second >> Tuple.first) staying)) []

            ( placements, present ) =
                plan (List.length olds) gone children

            afterRemovals =
                List.foldr (\index a -> Remove path (start + index) :: a) acc gone

            ( ( afterMoves, built ), _ ) =
                List.foldr (place path start)
                    ( ( afterRemovals, [] ), present )
                    (List.map2 Tuple.pair (List.indexedMap (\index child -> ( start + index, child )) children) placements)
        in
        ( afterMoves, built, survivors start children )


{-| Walk old and new children, each sorted by key, pairing those with the same
key: each new child's index with the old child's index and old self. The old
indices left over are of the children that are gone.
-}
match :
    List ( String, ( Int, Element msg ) )
    -> List ( String, Int )
    -> List ( Int, ( Int, Element msg ) )
    -> List Int
    -> ( List ( Int, ( Int, Element msg ) ), List Int )
match olds news matched removed =
    case olds of
        [] ->
            ( matched, removed )

        ( oldKey, ( oldIndex, old ) ) :: oldRest ->
            case news of
                [] ->
                    ( matched, List.foldl (\( _, ( index, _ ) ) r -> index :: r) removed olds )

                ( newKey, newIndex ) :: newRest ->
                    if oldKey == newKey then
                        match oldRest newRest (( newIndex, ( oldIndex, old ) ) :: matched) removed

                    else if oldKey < newKey then
                        match oldRest news matched (oldIndex :: removed)

                    else
                        match olds newRest matched removed


{-| A child between the ends, in the new order: one that was there before, with
its old position, whether it stays put, and its old and new selves, or one
that's new.
-}
type Child msg
    = Kept Int Bool (Element msg) (Element msg)
    | Added (Element msg)


{-| Each new child, in order, given those that were there before, in the new
order, and which of them stay put.
-}
describe : Int -> List ( String, Element msg ) -> List ( Int, ( Int, Element msg ) ) -> List Bool -> List (Child msg) -> List (Child msg)
describe index news staying stable acc =
    case news of
        [] ->
            List.reverse acc

        ( _, new ) :: newRest ->
            case staying of
                ( newIndex, ( position, old ) ) :: stayingRest ->
                    if newIndex == index then
                        case stable of
                            stays :: stableRest ->
                                describe (index + 1) newRest stayingRest stableRest (Kept position stays old new :: acc)

                            [] ->
                                describe (index + 1) newRest stayingRest [] (Kept position False old new :: acc)

                    else
                        describe (index + 1) newRest staying stable (Added new :: acc)

                [] ->
                    describe (index + 1) newRest staying stable (Added new :: acc)


{-| The children that were there before, at their final positions, with their
old and new selves.
-}
survivors : Int -> List (Child msg) -> List ( Int, Element msg, Element msg )
survivors start children =
    List.foldr
        (\child ( index, acc ) ->
            case child of
                Kept _ _ old new ->
                    ( index - 1, ( index, old, new ) :: acc )

                Added _ ->
                    ( index - 1, acc )
        )
        ( start + List.length children - 1, [] )
        children
        |> Tuple.second


newSelf : Child msg -> Element msg
newSelf child =
    case child of
        Kept _ _ _ new ->
            new

        Added new ->
            new


{-| Where each child is on screen as the children are put in order. Every place
a child can be has a slot, numbered in screen order: one for each old
position, and one just before the next child that stays put, or at the end,
for each child that moves or is new. So the screen at any moment is the slots
in use, in order, and a child's index is the number of slots in use before
its own, which a Fenwick tree counts in O(log n).
-}
type Placement
    = Stays
    | Moves Int Int
    | Arrives Int


{-| The placement of each child, and the slots in use before anything moves.
Positions are old indices, and `gone` holds those of the children that were
removed, in order.

The children that move or are new between two that stay put go, in order,
just before the second, or at the end. So the old position each goes before,
its group, never decreases in the new order, and is behind every old position
before it and in front of its own.

-}
plan : Int -> List Int -> List (Child msg) -> ( List Placement, Array Int )
plan oldCount gone children =
    let
        ( groups, _ ) =
            List.foldr
                (\child ( acc, next ) ->
                    case child of
                        Kept position True _ _ ->
                            ( Nothing :: acc, position )

                        _ ->
                            ( Just next :: acc, next )
                )
                ( [], oldCount )
                children

        ( goingBefore, slots ) =
            layout 0 oldCount (List.filterMap identity groups) gone 0 [] []

        oldSlot position =
            position + Maybe.withDefault 0 (Array.get position goingBefore)

        placements =
            List.map2 Tuple.pair children groups
                |> List.foldl
                    (\( child, group ) ( moving, acc ) ->
                        case group of
                            Nothing ->
                                ( moving, Stays :: acc )

                            Just before ->
                                case child of
                                    Kept position _ _ _ ->
                                        ( moving + 1, Moves (oldSlot position) (moving + before) :: acc )

                                    Added _ ->
                                        ( moving + 1, Arrives (moving + before) :: acc )
                    )
                    ( 0, [] )
                |> Tuple.second
                |> List.reverse
    in
    ( placements, fenwick slots )


{-| Lay the slots out in screen order: for each old position, the slots of the
children going just before it, then its own, and at the end the slots of those
going last. Returns, for each old position, how many slots of children going
before come before its own, and whether each slot is in use before anything
moves: an old position's is, unless its child was removed.
-}
layout : Int -> Int -> List Int -> List Int -> Int -> List Int -> List Int -> ( Array Int, List Int )
layout position oldCount groups gone before goingBefore slots =
    let
        ( count, laterGroups ) =
            leading position groups 0

        total =
            before + count

        withGroup =
            prepend count 0 slots
    in
    if position >= oldCount then
        ( Array.fromList (List.reverse (total :: goingBefore)), List.reverse withGroup )

    else
        case gone of
            removed :: laterGone ->
                if removed == position then
                    layout (position + 1) oldCount laterGroups laterGone total (total :: goingBefore) (0 :: withGroup)

                else
                    layout (position + 1) oldCount laterGroups gone total (total :: goingBefore) (1 :: withGroup)

            [] ->
                layout (position + 1) oldCount laterGroups [] total (total :: goingBefore) (1 :: withGroup)


{-| How many of a sorted list's first values are `value`, and the rest.
-}
leading : Int -> List Int -> Int -> ( Int, List Int )
leading value values count =
    case values of
        first :: rest ->
            if first == value then
                leading value rest (count + 1)

            else
                ( count, values )

        [] ->
            ( count, values )


prepend : Int -> a -> List a -> List a
prepend count value list =
    if count <= 0 then
        list

    else
        prepend (count - 1) value (value :: list)


{-| Put one child in place, working from the end of the new list, so the
child after it is already in place. A child that is new is built, and what it
built is kept at its final position, `index`. Slots count from the first
child being put in order, which is at `start`.
-}
place :
    Path
    -> Int
    -> ( ( Int, Child msg ), Placement )
    -> ( ( List Patch, List ( Int, Element msg ) ), Array Int )
    -> ( ( List Patch, List ( Int, Element msg ) ), Array Int )
place path start ( ( index, child ), placement ) ( ( acc, built ), present ) =
    case placement of
        Stays ->
            ( ( acc, built ), present )

        Arrives slot ->
            let
                new =
                    newSelf child

                kept =
                    Vdom.build new
            in
            ( ( Insert path (start + usedBefore slot present) (Vdom.toNode (Maybe.withDefault new kept)) :: acc, keep index kept built )
            , add slot 1 present
            )

        Moves fromSlot toSlot ->
            let
                from =
                    usedBefore fromSlot present

                without =
                    add fromSlot (negate 1) present

                to =
                    usedBefore toSlot without
            in
            ( ( if from == to then
                    acc

                else
                    Move path (start + from) (start + to) :: acc
              , built
              )
            , add toSlot 1 without
            )



-- SLOTS IN USE
--
-- A Fenwick tree: `add` and `usedBefore` take O(log n). Slots are numbered from 0,
-- and stored from 1.


{-| Build the tree in O(n), from whether each slot is in use (1) or not (0).
-}
fenwick : List Int -> Array Int
fenwick slots =
    let
        -- How many slots are in use before each one, and in all.
        before =
            List.foldl
                (\used acc ->
                    case acc of
                        total :: _ ->
                            (total + used) :: acc

                        [] ->
                            [ used ]
                )
                [ 0 ]
                slots
                |> List.reverse
                |> Array.fromList

        at index =
            Maybe.withDefault 0 (Array.get index before)
    in
    Array.initialize (Array.length before)
        (\index ->
            if index == 0 then
                0

            else
                at index - at (index - Bitwise.and index (negate index))
        )


add : Int -> Int -> Array Int -> Array Int
add slot amount tree =
    addHelp (slot + 1) amount tree


addHelp : Int -> Int -> Array Int -> Array Int
addHelp at amount tree =
    case Array.get at tree of
        Just value ->
            addHelp (at + Bitwise.and at (negate at)) amount (Array.set at (value + amount) tree)

        Nothing ->
            tree


{-| How many slots before this one are in use.
-}
usedBefore : Int -> Array Int -> Int
usedBefore slot tree =
    usedBeforeHelp slot tree 0


usedBeforeHelp : Int -> Array Int -> Int -> Int
usedBeforeHelp at tree total =
    if at <= 0 then
        total

    else
        usedBeforeHelp (at - Bitwise.and at (negate at)) tree (total + Maybe.withDefault 0 (Array.get at tree))


{-| For each of a sequence of distinct numbers, whether it's in a longest
increasing run of them, in O(n log n). `tails` holds the smallest last number
of an increasing run of each length found so far, and each number gets the
length of the longest run that ends with it. Walking back from the end then
picks one number of each length, from the longest down, each smaller than the
one picked after it.
-}
longestIncreasing : List Int -> List Bool
longestIncreasing values =
    let
        ( lengths, tails ) =
            List.foldl
                (\value ( acc, sofar ) ->
                    let
                        count =
                            Array.length sofar

                        length =
                            -- Numbers that are already in order are the common
                            -- case, so try the end first.
                            if count > 0 && Maybe.withDefault 0 (Array.get (count - 1) sofar) < value then
                                count

                            else
                                firstNotBelow value sofar 0 count
                    in
                    ( (length + 1) :: acc
                    , if length == count then
                        Array.push value sofar

                      else
                        Array.set length value sofar
                    )
                )
                ( [], Array.empty )
                values
    in
    pickRun lengths (Array.length tails) []


firstNotBelow : Int -> Array Int -> Int -> Int -> Int
firstNotBelow value tails low high =
    if low >= high then
        low

    else
        let
            middle =
                (low + high) // 2
        in
        if Maybe.withDefault 0 (Array.get middle tails) < value then
            firstNotBelow value tails (middle + 1) high

        else
            firstNotBelow value tails low middle


{-| Walk back from the end, picking a number of each length in turn, from the
longest run's length down. Each is smaller than the one picked after it: had
it been bigger, the number of one length less that ends a run with the one
picked after it would have come before it, and made its own run one longer.
-}
pickRun : List Int -> Int -> List Bool -> List Bool
pickRun lengths need acc =
    case lengths of
        length :: rest ->
            if length == need then
                pickRun rest (need - 1) (True :: acc)

            else
                pickRun rest need (False :: acc)

        [] ->
            acc


diffFacts : Path -> Vdom.Facts msg -> Vdom.Facts msg -> List Patch -> List Patch
diffFacts path old new acc =
    acc
        |> diffDict (==)
            (SetAttribute path)
            (RemoveAttribute path)
            old.attrs
            new.attrs
        |> diffDict sameValue
            (SetProperty path)
            (RemoveProperty path)
            old.props
            new.props
        -- Only the options are compared. Decoders can't be compared and don't
        -- need to be: they never leave Elm, and routing always uses the
        -- current tree's decoder.
        |> diffDict (\( a, _ ) ( b, _ ) -> a == b)
            (\name ( options, _ ) -> SetEvent path name options)
            (RemoveEvent path)
            old.events
            new.events


{-| Whether two lists of attributes are the same, one by one, in which case
they set the same things. Handlers count as the same when their names and
options are: as in `diffFacts`, decoders aren't compared.
-}
sameAttributes : List (Vdom.Attribute kind msg) -> List (Vdom.Attribute kind msg) -> Bool
sameAttributes olds news =
    case olds of
        old :: oldRest ->
            case news of
                new :: newRest ->
                    if sameAttribute old new then
                        sameAttributes oldRest newRest

                    else
                        False

                [] ->
                    False

        [] ->
            List.isEmpty news


sameAttribute : Vdom.Attribute kind msg -> Vdom.Attribute kind msg -> Bool
sameAttribute old new =
    case old of
        Vdom.Attr oldName oldValue ->
            case new of
                Vdom.Attr newName newValue ->
                    oldValue == newValue && oldName == newName

                _ ->
                    False

        Vdom.On oldName _ ->
            case new of
                Vdom.On newName _ ->
                    oldName == newName

                _ ->
                    False

        Vdom.Prop oldName oldValue ->
            case new of
                Vdom.Prop newName newValue ->
                    oldName == newName && sameValue oldValue newValue

                _ ->
                    False

        Vdom.Options oldOptions oldInner ->
            case new of
                Vdom.Options newOptions newInner ->
                    oldOptions == newOptions && sameAttribute oldInner newInner

                _ ->
                    False

        Vdom.NoAttribute ->
            case new of
                Vdom.NoAttribute ->
                    True

                _ ->
                    False


diffDict : (v -> v -> Bool) -> (String -> v -> Patch) -> (String -> Patch) -> Dict String v -> Dict String v -> List Patch -> List Patch
diffDict same set remove old new acc =
    Dict.merge
        (\key _ a -> remove key :: a)
        (\key o n a ->
            if same o n then
                a

            else
                set key n :: a
        )
        (\key n a -> set key n :: a)
        old
        new
        acc


{-| `(==)` on JSON values is unreliable in Elm, so compare canonical encodings.
-}
sameValue : Value -> Value -> Bool
sameValue a b =
    Encode.encode 0 a == Encode.encode 0 b



-- WIRE FORMAT


encode : List Patch -> Value
encode patches =
    Encode.list encodePatch patches


encodePatch : Patch -> Value
encodePatch patch =
    case patch of
        Replace path node ->
            op "replace" path [ ( "node", Vdom.encodeNode node ) ]

        SetText path content ->
            op "set-text" path [ ( "text", Encode.string content ) ]

        SetHtml path content ->
            op "set-html" path [ ( "html", Encode.string content ) ]

        SetAttribute path name value ->
            op "set-attr" path [ ( "name", Encode.string name ), ( "value", Encode.string value ) ]

        RemoveAttribute path name ->
            op "remove-attr" path [ ( "name", Encode.string name ) ]

        SetProperty path name value ->
            op "set-prop" path [ ( "name", Encode.string name ), ( "value", value ) ]

        RemoveProperty path name ->
            op "remove-prop" path [ ( "name", Encode.string name ) ]

        SetEvent path name options ->
            op "set-event" path [ ( "name", Encode.string name ), ( "options", Vdom.encodeOptions options ) ]

        RemoveEvent path name ->
            op "remove-event" path [ ( "name", Encode.string name ) ]

        Append path nodes ->
            op "append" path [ ( "nodes", Encode.list Vdom.encodeNode nodes ) ]

        Truncate path length ->
            op "truncate" path [ ( "length", Encode.int length ) ]

        Insert path index node ->
            op "insert" path [ ( "index", Encode.int index ), ( "node", Vdom.encodeNode node ) ]

        Move path from to ->
            op "move" path [ ( "from", Encode.int from ), ( "to", Encode.int to ) ]

        Remove path index ->
            op "remove" path [ ( "index", Encode.int index ) ]


op : String -> Path -> List ( String, Value ) -> Value
op name path fields =
    Encode.object (( "op", Encode.string name ) :: ( "path", Encode.list Encode.int path ) :: fields)
