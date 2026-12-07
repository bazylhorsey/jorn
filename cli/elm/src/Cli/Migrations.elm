module Cli.Migrations exposing
    ( Plan
    , countTodos
    , freeze
    , frozenVersion
    , migrationName
    , scaffold
    , shape
    , writeMigrations
    )

{-| The versions of a model that `jorn codecs --migrations` keeps, so that a
model saved by an older version of an app can still be read by a newer one.

Each version is a copy of the app's own types that the model reaches, in
modules under migrations/ named for the version: version 2 of `Types` is
`V2.Types`. `jorn codecs --new-version` saves the types as they are as the
next version, once they've changed since the last one, and writes a
migration between the two, `V1ToV2.migrate : V1.Types.Model ->
V2.Types.Model`, with a `Debug.todo` wherever it couldn't tell what to do.

The generated `Codecs.Migrations` saves a model with its version and reads
any version there's a chain of migrations from. The newest version is the
types as they are, so its JSON is the model's own.

-}

import Cli.ElmType exposing (Decl(..), Key, Ty(..), declRefs, expand, generics, quote, substitute, unique, wrap)
import Dict exposing (Dict)
import Elm.Parser
import Elm.Syntax.Declaration as Declaration
import Elm.Syntax.Exposing as Exposing
import Elm.Syntax.Expression as Expression exposing (Expression)
import Elm.Syntax.Node as Node exposing (Node)
import Set exposing (Set)



-- NAMES


{-| The version a module holds, and the module it's a version of:
`V2.Types` is version 2 of `Types`.
-}
frozenVersion : String -> Maybe ( Int, String )
frozenVersion moduleName =
    case String.split "." moduleName of
        first :: ((_ :: _) as rest) ->
            versionNumber first |> Maybe.map (\version -> ( version, String.join "." rest ))

        _ ->
            Nothing


versionNumber : String -> Maybe Int
versionNumber name =
    if String.startsWith "V" name then
        String.toInt (String.dropLeft 1 name)
            |> Maybe.andThen
                (\version ->
                    if version >= 1 && "V" ++ String.fromInt version == name then
                        Just version

                    else
                        Nothing
                )

    else
        Nothing


prefix : Int -> String
prefix version =
    "V" ++ String.fromInt version ++ "."


{-| The module that migrates a model from one version to another.
-}
migrationName : Int -> Int -> String
migrationName from to =
    "V" ++ String.fromInt from ++ "ToV" ++ String.fromInt to



-- SHAPES


{-| The app's own types that a type reaches, through the app's own types
only: not package types, or ones with codecs of their own.
-}
reach : (String -> Bool) -> Dict Key Decl -> Key -> List Key
reach own found root =
    let
        go seen queue kept =
            case queue of
                [] ->
                    List.reverse kept

                key :: rest ->
                    if Set.member key seen || not (own (Tuple.first key)) then
                        go seen rest kept

                    else
                        case Dict.get key found of
                            Just (Manual _) ->
                                go (Set.insert key seen) rest kept

                            Just decl ->
                                go (Set.insert key seen) (rest ++ declRefs decl) (key :: kept)

                            Nothing ->
                                go (Set.insert key seen) rest kept
    in
    go Set.empty [ root ] []


{-| What two versions of a model have to agree on to be the same: the app's
own types it reaches, with the version taken out of their modules' names,
fields and constructors in order, and type variables by position.
-}
shape : (String -> Bool) -> (String -> String) -> Dict Key Decl -> Key -> Dict Key Decl
shape own strip found root =
    let
        stripKey ( moduleName, name ) =
            if own moduleName then
                ( strip moduleName, name )

            else
                ( moduleName, name )

        positions names =
            Dict.fromList (List.indexedMap (\i name -> ( name, String.fromInt i )) names)

        normal vars ty =
            case ty of
                Var name ->
                    Var (Dict.get name vars |> Maybe.withDefault name)

                Ref key args ->
                    Ref (stripKey key) (List.map (normal vars) args)

                Record fields ->
                    Record (List.sortBy Tuple.first (List.map (Tuple.mapSecond (normal vars)) fields))

                Tuple items ->
                    Tuple (List.map (normal vars) items)

        normalDecl decl =
            case decl of
                Alias names body ->
                    Alias (List.map (\name -> Dict.get name (positions names) |> Maybe.withDefault name) names) (normal (positions names) body)

                Custom names constructors ->
                    Custom (List.map (\name -> Dict.get name (positions names) |> Maybe.withDefault name) names)
                        (List.sortBy Tuple.first (List.map (Tuple.mapSecond (List.map (normal (positions names)))) constructors))

                Manual names ->
                    Manual names
    in
    reach own found root
        |> List.filterMap (\key -> Dict.get key found |> Maybe.map (\decl -> ( stripKey key, normalDecl decl )))
        |> Dict.fromList



-- FREEZING


{-| Copies of the app's own types that a model reaches, as the modules of a
new version: their names, and their text.
-}
freeze : Int -> (String -> Bool) -> (String -> List String) -> Dict Key Decl -> Key -> List ( String, String )
freeze version own order found root =
    let
        keys =
            reach own found root
    in
    keys
        |> List.map Tuple.first
        |> unique
        |> List.sort
        |> List.map
            (\moduleName ->
                let
                    decls =
                        order moduleName
                            |> List.filterMap
                                (\name ->
                                    if List.member ( moduleName, name ) keys then
                                        Dict.get ( moduleName, name ) found |> Maybe.map (Tuple.pair name)

                                    else
                                        Nothing
                                )
                in
                ( prefix version ++ moduleName, frozenModule version (Set.fromList keys) moduleName decls )
            )


{-| What the types in a version's module are written with: the types the
version has copies of, which it names by its own modules, and the rest,
like packages' types and types with codecs of their own, which it names as
they are.
-}
type alias Writer =
    { version : Int
    , frozen : Set Key
    , self : String
    , locals : Set String
    }


frozenModule : Int -> Set Key -> String -> List ( String, Decl ) -> String
frozenModule version frozen moduleName decls =
    let
        writer =
            { version = version, frozen = frozen, self = moduleName, locals = Set.fromList (List.map Tuple.first decls) }

        imports =
            decls
                |> List.concatMap (Tuple.second >> declRefs)
                |> List.filterMap (importFor writer)
                |> unique
                |> List.sort
                |> List.map (\line -> "import " ++ line ++ "\n")
                |> String.concat
    in
    "module "
        ++ prefix version
        ++ moduleName
        ++ " exposing (..)\n\n{-| Version "
        ++ String.fromInt version
        ++ " of the types in "
        ++ moduleName
        ++ ", which jorn codecs --new-version saved\nso that models saved by version "
        ++ String.fromInt version
        ++ " can still be read. Don't edit it.\n-}\n\n"
        ++ (if imports == "" then
                ""

            else
                imports ++ "\n"
           )
        ++ "\n"
        ++ String.join "\n\n\n" (List.map (\( name, decl ) -> declText writer name decl) decls)
        ++ "\n"


{-| The types Elm names without a module.
-}
bare : Dict Key String
bare =
    Dict.fromList
        [ ( ( "Basics", "Int" ), "Int" )
        , ( ( "Basics", "Float" ), "Float" )
        , ( ( "Basics", "Bool" ), "Bool" )
        , ( ( "Basics", "Never" ), "Never" )
        , ( ( "Basics", "Order" ), "Order" )
        , ( ( "String", "String" ), "String" )
        , ( ( "Char", "Char" ), "Char" )
        , ( ( "Maybe", "Maybe" ), "Maybe" )
        , ( ( "List", "List" ), "List" )
        , ( ( "Result", "Result" ), "Result" )
        ]


refName : Writer -> Key -> String
refName writer ( moduleName, name ) =
    if Set.member ( moduleName, name ) writer.frozen then
        if moduleName == writer.self then
            name

        else
            prefix writer.version ++ moduleName ++ "." ++ name

    else
        case Dict.get ( moduleName, name ) bare of
            Just short ->
                if Set.member short writer.locals then
                    moduleName ++ "." ++ name

                else
                    short

            Nothing ->
                moduleName ++ "." ++ name


importFor : Writer -> Key -> Maybe String
importFor writer ( moduleName, name ) =
    if Set.member ( moduleName, name ) writer.frozen then
        if moduleName == writer.self then
            Nothing

        else
            Just (prefix writer.version ++ moduleName)

    else if Dict.member ( moduleName, name ) bare then
        Nothing

    else
        Just moduleName


typeText : Writer -> Ty -> String
typeText writer ty =
    case ty of
        Var name ->
            name

        Record [] ->
            "{}"

        Record fields ->
            "{ " ++ String.join ", " (List.map (\( field, fieldTy ) -> field ++ " : " ++ typeText writer fieldTy) fields) ++ " }"

        Tuple [] ->
            "()"

        Tuple items ->
            "( " ++ String.join ", " (List.map (typeText writer) items) ++ " )"

        Ref key args ->
            String.join " " (refName writer key :: List.map (argText writer) args)


argText : Writer -> Ty -> String
argText writer ty =
    case ty of
        Ref _ (_ :: _) ->
            "(" ++ typeText writer ty ++ ")"

        _ ->
            typeText writer ty


declText : Writer -> String -> Decl -> String
declText writer name decl =
    let
        head names =
            String.join " " (name :: names)
    in
    case decl of
        Alias names (Record (first :: rest)) ->
            let
                field ( fieldName, fieldTy ) =
                    fieldName ++ " : " ++ typeText writer fieldTy
            in
            "type alias "
                ++ head names
                ++ " =\n    { "
                ++ field first
                ++ String.concat (List.map (\next -> "\n    , " ++ field next) rest)
                ++ "\n    }"

        Alias names body ->
            "type alias " ++ head names ++ " =\n    " ++ typeText writer body

        Custom names constructors ->
            "type "
                ++ head names
                ++ String.concat
                    (List.indexedMap
                        (\i ( constructor, args ) ->
                            (if i == 0 then
                                "\n    = "

                             else
                                "\n    | "
                            )
                                ++ String.join " " (constructor :: List.map (argText writer) args)
                        )
                        constructors
                    )

        Manual _ ->
            ""



-- SCAFFOLDING


{-| How to turn a value of a type in the older version into the newer one.
-}
type Conv
    = Same
    | Fn String
    | Build (String -> String)
    | Todo String


type alias Sides =
    { found : Dict Key Decl
    , old : Int
    , new : Int
    , names : Key -> String
    }


{-| The module of a version's own type, without the version.
-}
ownModule : Int -> String -> Maybe String
ownModule version moduleName =
    if String.startsWith (prefix version) moduleName then
        Just (String.dropLeft (String.length (prefix version)) moduleName)

    else
        Nothing


{-| The migration from one version to the next, as jorn codecs can write it:
its name, and its text.
-}
scaffold : Dict Key Decl -> Int -> Int -> Key -> ( String, String )
scaffold found old new root =
    let
        sides names =
            { found = found, old = old, new = new, names = names }

        discover queue seen =
            case queue of
                [] ->
                    List.reverse seen

                key :: rest ->
                    if List.member key seen then
                        discover rest seen

                    else
                        discover (rest ++ Tuple.second (converter (sides (\_ -> "")) key "")) (key :: seen)

        keys =
            discover [ root ] []

        nameOf key =
            if key == root then
                "migrate"

            else if List.length (List.filter (\other -> Tuple.second other == Tuple.second key) keys) > 1 then
                "migrate" ++ String.replace "." "" (Tuple.first key) ++ Tuple.second key

            else
                "migrate" ++ Tuple.second key

        functions =
            List.map (\key -> Tuple.first (converter (sides nameOf) key (nameOf key))) keys

        imports =
            (List.concatMap (\( moduleName, _ ) -> [ prefix old ++ moduleName, prefix new ++ moduleName ]) keys
                ++ List.filter (\moduleName -> List.any (String.contains (moduleName ++ ".map")) functions) [ "Array", "Dict" ]
            )
                |> unique
                |> List.sort
                |> List.map (\line -> "import " ++ line ++ "\n")
                |> String.concat

        name =
            migrationName old new
    in
    ( name
    , "module "
        ++ name
        ++ " exposing (migrate)\n\n{-| Turns a model saved by version "
        ++ String.fromInt old
        ++ " of "
        ++ Tuple.first root
        ++ "."
        ++ Tuple.second root
        ++ " into version "
        ++ String.fromInt new
        ++ ".\n\njorn codecs --new-version started it from the two versions in migrations/,\nwith a Debug.todo for each new field, changed type and constructor that's\ngone. elm make --optimize refuses Debug.todo, and jorn codecs --check fails\nwhile one is left.\n\n-}\n\n"
        ++ imports
        ++ "\n\n"
        ++ String.join "\n\n\n" functions
        ++ "\n"
    )


{-| The function that turns one type, as the older version has it, into the
newer one's, and the types it needs functions for too.
-}
converter : Sides -> Key -> String -> ( String, List Key )
converter sides (( moduleName, typeName ) as key) name =
    let
        oldKey =
            ( prefix sides.old ++ moduleName, typeName )

        newKey =
            ( prefix sides.new ++ moduleName, typeName )

        oldDecl =
            Dict.get oldKey sides.found |> Maybe.withDefault (Manual [])

        newDecl =
            Dict.get newKey sides.found |> Maybe.withDefault (Manual [])

        oldVars =
            generics oldDecl

        newVars =
            List.map (\var -> var ++ "New") (generics newDecl)

        vars =
            Dict.fromList (List.map2 (\oldVar newVar -> ( oldVar, ( String.dropRight 3 newVar, "migrate_" ++ oldVar ) )) oldVars newVars)

        typeHead version given =
            String.join " " ((prefix version ++ moduleName ++ "." ++ typeName) :: given)

        signature =
            name
                ++ " : "
                ++ String.concat (List.map2 (\oldVar newVar -> "(" ++ oldVar ++ " -> " ++ newVar ++ ") -> ") oldVars newVars)
                ++ typeHead sides.old oldVars
                ++ " -> "
                ++ typeHead sides.new newVars
                ++ "\n"
                ++ name
                ++ String.concat (List.map (\oldVar -> " migrate_" ++ oldVar) oldVars)
                ++ " old =\n    "

        path =
            moduleName ++ "." ++ typeName

        ( body, needs ) =
            case ( oldDecl, newDecl ) of
                ( Custom _ oldConstructors, Custom _ newConstructors ) ->
                    let
                        branches =
                            List.map (branch sides vars path moduleName newConstructors) oldConstructors
                    in
                    ( "case old of\n" ++ String.join "\n\n" (List.map Tuple.first branches)
                    , List.concatMap Tuple.second branches
                    )

                ( Alias _ (Record oldFields), Alias _ (Record ((_ :: _) as newFields)) ) ->
                    let
                        fields =
                            List.map (fieldConv sides vars 1 path oldFields) newFields
                    in
                    ( "{ "
                        ++ String.join "\n    , " (List.map (\( field, ( conv, _ ) ) -> field ++ " = " ++ applyConv conv ("old." ++ field)) fields)
                        ++ "\n    }"
                    , List.concatMap (Tuple.second >> Tuple.second) fields
                    )

                _ ->
                    -- Not the same kind of type in both, or an alias of
                    -- something other than a record: what they stand for,
                    -- compared as it is.
                    let
                        ( conv, more ) =
                            convert sides
                                vars
                                1
                                path
                                (expandOne sides.found (Ref oldKey (List.map Var oldVars)))
                                (expandOne sides.found (Ref newKey (List.map (\var -> Var (String.dropRight 3 var)) newVars)))
                    in
                    ( applyConv conv "old", more )
    in
    ( signature ++ body, List.filter ((/=) key) needs )


branch : Sides -> Dict String ( String, String ) -> String -> String -> List ( String, List Ty ) -> ( String, List Ty ) -> ( String, List Key )
branch sides vars path moduleName newConstructors ( constructor, oldArgs ) =
    let
        pattern binders =
            "        " ++ String.join " " ((prefix sides.old ++ moduleName ++ "." ++ constructor) :: binders) ++ " ->\n            "

        todo why =
            ( pattern (List.map (\_ -> "_") oldArgs) ++ "Debug.todo " ++ quote why, [] )
    in
    case List.filter (\( name, _ ) -> name == constructor) newConstructors of
        ( _, newArgs ) :: _ ->
            if List.length newArgs /= List.length oldArgs then
                todo (path ++ "." ++ constructor ++ " took " ++ values (List.length oldArgs) ++ ", takes " ++ values (List.length newArgs) ++ " now")

            else
                let
                    binders =
                        List.indexedMap (\i _ -> "a" ++ String.fromInt i) oldArgs

                    convs =
                        List.map3
                            (\i oldArg newArg ->
                                convert sides vars 1 (path ++ "." ++ constructor ++ valueNumber (List.length oldArgs) i) oldArg newArg
                            )
                            (List.range 0 (List.length oldArgs - 1))
                            oldArgs
                            newArgs
                in
                ( pattern binders
                    ++ String.join " "
                        ((prefix sides.new ++ moduleName ++ "." ++ constructor)
                            :: List.map2 (\( conv, _ ) binder -> argument (applyConv conv binder)) convs binders
                        )
                , List.concatMap Tuple.second convs
                )

        [] ->
            todo (path ++ "." ++ constructor ++ " is gone: pick what it becomes")


values : Int -> String
values count =
    if count == 1 then
        "1 value"

    else
        String.fromInt count ++ " values"


valueNumber : Int -> Int -> String
valueNumber count i =
    if count == 1 then
        ""

    else
        " value " ++ String.fromInt (i + 1)


{-| A new field, made from the old field of the same name if there is one.
-}
fieldConv : Sides -> Dict String ( String, String ) -> Int -> String -> List ( String, Ty ) -> ( String, Ty ) -> ( String, ( Conv, List Key ) )
fieldConv sides vars depth path oldFields ( field, newTy ) =
    ( field
    , case List.filter (\( name, _ ) -> name == field) oldFields of
        ( _, oldTy ) :: _ ->
            convert sides vars depth (path ++ "." ++ field) oldTy newTy

        [] ->
            ( Todo (path ++ "." ++ field ++ " is new: give it a value"), [] )
    )


{-| How to turn a value of the old type into the new one. A type of the
app's own that both versions have, by the same name, gets a function of its
own, which the second part asks for.
-}
convert : Sides -> Dict String ( String, String ) -> Int -> String -> Ty -> Ty -> ( Conv, List Key )
convert sides vars depth path old new =
    let
        todo =
            ( Todo (path ++ " was " ++ showTy sides old ++ ", is " ++ showTy sides new ++ " now"), [] )
    in
    if same sides old new then
        ( Same, [] )

    else
        case namedPair sides old new of
            Just ( key, ( oldArgs, newArgs ) ) ->
                if List.length oldArgs /= List.length newArgs then
                    todo

                else
                    let
                        args =
                            List.map2 (convert sides vars (depth + 1) path) oldArgs newArgs
                    in
                    if List.any (Tuple.first >> isTodo) args then
                        todo

                    else
                        ( Fn (String.join " " (sides.names key :: List.map (Tuple.first >> argFn depth) args))
                        , key :: List.concatMap Tuple.second args
                        )

            Nothing ->
                let
                    oldExpanded =
                        expandOne sides.found old

                    newExpanded =
                        expandOne sides.found new
                in
                if oldExpanded /= old || newExpanded /= new then
                    convert sides vars depth path oldExpanded newExpanded

                else
                    structural sides vars depth path old new |> Maybe.withDefault todo


structural : Sides -> Dict String ( String, String ) -> Int -> String -> Ty -> Ty -> Maybe ( Conv, List Key )
structural sides vars depth path old new =
    let
        inner a b =
            convert sides vars (depth + 1) path a b

        mapped mapName a b =
            case inner a b of
                ( Todo _, _ ) ->
                    Nothing

                ( Same, more ) ->
                    Just ( Same, more )

                ( conv, more ) ->
                    Just ( Fn (mapName ++ " " ++ argFn depth conv), more )

        binder =
            "v" ++ String.fromInt depth
    in
    case ( old, new ) of
        ( Var oldVar, Var newVar ) ->
            case Dict.get oldVar vars of
                Just ( counterpart, param ) ->
                    if counterpart == newVar then
                        Just ( Fn param, [] )

                    else
                        Nothing

                Nothing ->
                    Nothing

        ( Ref ( "List", "List" ) [ a ], Ref ( "List", "List" ) [ b ] ) ->
            mapped "List.map" a b

        ( Ref ( "Array", "Array" ) [ a ], Ref ( "Array", "Array" ) [ b ] ) ->
            mapped "Array.map" a b

        ( Ref ( "Maybe", "Maybe" ) [ a ], Ref ( "Maybe", "Maybe" ) [ b ] ) ->
            mapped "Maybe.map" a b

        ( Ref ( "Dict", "Dict" ) [ oldKey, a ], Ref ( "Dict", "Dict" ) [ newKey, b ] ) ->
            if same sides oldKey newKey then
                case inner a b of
                    ( Todo _, _ ) ->
                        Nothing

                    ( conv, more ) ->
                        Just ( Fn ("Dict.map (\\_ " ++ binder ++ " -> " ++ applyConv conv binder ++ ")"), more )

            else
                Nothing

        ( Ref ( "Result", "Result" ) [ oldError, a ], Ref ( "Result", "Result" ) [ newError, b ] ) ->
            case ( inner oldError newError, inner a b ) of
                ( ( Todo _, _ ), _ ) ->
                    Nothing

                ( _, ( Todo _, _ ) ) ->
                    Nothing

                ( ( errorConv, errorNeeds ), ( valueConv, valueNeeds ) ) ->
                    Just
                        ( case ( errorConv, valueConv ) of
                            ( Same, _ ) ->
                                Fn ("Result.map " ++ argFn depth valueConv)

                            ( _, Same ) ->
                                Fn ("Result.mapError " ++ argFn depth errorConv)

                            _ ->
                                Fn ("Result.map " ++ argFn depth valueConv ++ " >> Result.mapError " ++ argFn depth errorConv)
                        , errorNeeds ++ valueNeeds
                        )

        ( Record _, Record [] ) ->
            Just ( Build (\_ -> "{}"), [] )

        ( Record oldFields, Record newFields ) ->
            let
                fields =
                    List.map (fieldConv sides vars depth path oldFields) newFields
            in
            Just
                ( Build (\expression -> "{ " ++ String.join ", " (List.map (\( field, ( conv, _ ) ) -> field ++ " = " ++ applyConv conv (expression ++ "." ++ field)) fields) ++ " }")
                , List.concatMap (Tuple.second >> Tuple.second) fields
                )

        ( Tuple [ a, b ], Tuple [ c, d ] ) ->
            case ( inner a c, inner b d ) of
                ( ( Todo _, _ ), _ ) ->
                    Nothing

                ( _, ( Todo _, _ ) ) ->
                    Nothing

                ( ( first, firstNeeds ), ( second, secondNeeds ) ) ->
                    Just
                        ( case ( first, second ) of
                            ( _, Same ) ->
                                Fn ("Tuple.mapFirst " ++ argFn depth first)

                            ( Same, _ ) ->
                                Fn ("Tuple.mapSecond " ++ argFn depth second)

                            _ ->
                                Fn ("Tuple.mapBoth " ++ argFn depth first ++ " " ++ argFn depth second)
                        , firstNeeds ++ secondNeeds
                        )

        ( Tuple [ a, b, c ], Tuple [ d, e, f ] ) ->
            let
                convs =
                    [ inner a d, inner b e, inner c f ]

                names =
                    List.map (\name -> name ++ String.fromInt depth) [ "first", "second", "third" ]
            in
            if List.any (Tuple.first >> isTodo) convs then
                Nothing

            else
                Just
                    ( Fn ("\\( " ++ String.join ", " names ++ " ) -> ( " ++ String.join ", " (List.map2 (\( conv, _ ) name -> applyConv conv name) convs names) ++ " )")
                    , List.concatMap Tuple.second convs
                    )

        _ ->
            Nothing


isTodo : Conv -> Bool
isTodo conv =
    case conv of
        Todo _ ->
            True

        _ ->
            False


{-| Whether two types are the same type in Elm: with their aliases taken
away, and no type of the app's own, whose versions differ by module.
-}
same : Sides -> Ty -> Ty -> Bool
same sides old new =
    let
        expandAll ty =
            case expand sides.found ty of
                Ref key args ->
                    Ref key (List.map expandAll args)

                Record fields ->
                    Record (List.map (Tuple.mapSecond expandAll) fields)

                Tuple items ->
                    Tuple (List.map expandAll items)

                Var name ->
                    Var name

        hasVars ty =
            case ty of
                Var _ ->
                    True

                Ref _ args ->
                    List.any hasVars args

                Record fields ->
                    List.any (Tuple.second >> hasVars) fields

                Tuple items ->
                    List.any hasVars items

        oldAll =
            expandAll old
    in
    not (hasVars oldAll) && oldAll == expandAll new


{-| Two references to a type of the app's own that both versions have by the
same name and kind, which gets a function of its own: a custom type, or a
record.
-}
namedPair : Sides -> Ty -> Ty -> Maybe ( Key, ( List Ty, List Ty ) )
namedPair sides old new =
    case ( old, new ) of
        ( Ref ( oldModule, oldName ) oldArgs, Ref ( newModule, newName ) newArgs ) ->
            case ( ownModule sides.old oldModule, ownModule sides.new newModule ) of
                ( Just oldOwn, Just newOwn ) ->
                    if oldOwn == newOwn && oldName == newName && kind (Dict.get ( oldModule, oldName ) sides.found) /= Nothing && kind (Dict.get ( oldModule, oldName ) sides.found) == kind (Dict.get ( newModule, newName ) sides.found) then
                        Just ( ( oldOwn, oldName ), ( oldArgs, newArgs ) )

                    else
                        Nothing

                _ ->
                    Nothing

        _ ->
            Nothing


kind : Maybe Decl -> Maybe String
kind decl =
    case decl of
        Just (Custom _ _) ->
            Just "custom"

        Just (Alias _ (Record _)) ->
            Just "record"

        _ ->
            Nothing


expandOne : Dict Key Decl -> Ty -> Ty
expandOne found ty =
    case ty of
        Ref key args ->
            case Dict.get key found of
                Just (Alias names body) ->
                    substitute (Dict.fromList (List.map2 Tuple.pair names args)) body

                _ ->
                    ty

        _ ->
            ty


applyConv : Conv -> String -> String
applyConv conv expression =
    case conv of
        Same ->
            expression

        Fn function ->
            (if String.startsWith "\\" function || String.contains " >> " function then
                "(" ++ function ++ ")"

             else
                function
            )
                ++ " "
                ++ wrap expression

        Build build ->
            build expression

        Todo why ->
            "Debug.todo " ++ quote why


{-| A function from the old type to the new, to pass to another.
-}
argFn : Int -> Conv -> String
argFn depth conv =
    case conv of
        Same ->
            "identity"

        Fn function ->
            wrap function

        Build build ->
            "(\\v" ++ String.fromInt depth ++ " -> " ++ build ("v" ++ String.fromInt depth) ++ ")"

        Todo why ->
            "(\\_ -> Debug.todo " ++ quote why ++ ")"


{-| An expression as a constructor's argument.
-}
argument : String -> String
argument expression =
    if String.startsWith "{" expression then
        expression

    else
        wrap expression


{-| A type for people, with the version taken out.
-}
showTy : Sides -> Ty -> String
showTy sides ty =
    case ty of
        Var name ->
            name

        Record [] ->
            "{}"

        Record fields ->
            "{ " ++ String.join ", " (List.map (\( field, fieldTy ) -> field ++ " : " ++ showTy sides fieldTy) fields) ++ " }"

        Tuple [] ->
            "()"

        Tuple items ->
            "( " ++ String.join ", " (List.map (showTy sides) items) ++ " )"

        Ref ( moduleName, name ) args ->
            let
                shown =
                    if ownModule sides.old moduleName /= Nothing || ownModule sides.new moduleName /= Nothing || Dict.member ( moduleName, name ) bare then
                        name

                    else
                        moduleName ++ "." ++ name
            in
            String.join " "
                (shown
                    :: List.map
                        (\arg ->
                            case arg of
                                Ref _ (_ :: _) ->
                                    "(" ++ showTy sides arg ++ ")"

                                _ ->
                                    showTy sides arg
                        )
                        args
                )



-- TODOS


{-| How many `Debug.todo` a module has left, or nothing if it doesn't parse.
-}
countTodos : String -> Maybe Int
countTodos text =
    case Elm.Parser.parseToFile text of
        Err _ ->
            Nothing

        Ok file ->
            let
                debugImports =
                    List.filter (\import_ -> Node.value import_.moduleName == [ "Debug" ]) (List.map Node.value file.imports)

                qualifiers =
                    [ "Debug" ] :: List.filterMap (.moduleAlias >> Maybe.map Node.value) debugImports

                exposed =
                    List.any
                        (\import_ ->
                            case Maybe.map Node.value import_.exposingList of
                                Just (Exposing.All _) ->
                                    True

                                Just (Exposing.Explicit names) ->
                                    List.any (\name -> Node.value name == Exposing.FunctionExpose "todo") names

                                Nothing ->
                                    False
                        )
                        debugImports

                isTodoCall moduleName name =
                    name == "todo" && (List.member moduleName qualifiers || (moduleName == [] && exposed))
            in
            Just
                (List.sum
                    (List.map
                        (\declaration ->
                            case Node.value declaration of
                                Declaration.FunctionDeclaration function ->
                                    todosIn isTodoCall (Node.value function.declaration).expression

                                _ ->
                                    0
                        )
                        file.declarations
                    )
                )


todosIn : (List String -> String -> Bool) -> Node Expression -> Int
todosIn isTodoCall node =
    let
        all =
            List.map (todosIn isTodoCall) >> List.sum
    in
    case Node.value node of
        Expression.FunctionOrValue moduleName name ->
            if isTodoCall moduleName name then
                1

            else
                0

        Expression.Application items ->
            all items

        Expression.OperatorApplication _ _ left right ->
            all [ left, right ]

        Expression.IfBlock condition yes no ->
            all [ condition, yes, no ]

        Expression.Negation inner ->
            todosIn isTodoCall inner

        Expression.TupledExpression items ->
            all items

        Expression.ParenthesizedExpression inner ->
            todosIn isTodoCall inner

        Expression.LetExpression block ->
            todosIn isTodoCall block.expression
                + List.sum
                    (List.map
                        (\declaration ->
                            case Node.value declaration of
                                Expression.LetFunction function ->
                                    todosIn isTodoCall (Node.value function.declaration).expression

                                Expression.LetDestructuring _ expression ->
                                    todosIn isTodoCall expression
                        )
                        block.declarations
                    )

        Expression.CaseExpression block ->
            todosIn isTodoCall block.expression + all (List.map Tuple.second block.cases)

        Expression.LambdaExpression lambda ->
            todosIn isTodoCall lambda.expression

        Expression.RecordExpr setters ->
            all (List.map (Node.value >> Tuple.second) setters)

        Expression.ListExpr items ->
            all items

        Expression.RecordAccess record _ ->
            todosIn isTodoCall record

        Expression.RecordUpdateExpression _ setters ->
            all (List.map (Node.value >> Tuple.second) setters)

        _ ->
            0



-- CODECS.MIGRATIONS


{-| What the generated Codecs.Migrations covers: the model, the versions in
migrations/, and the version this code saves, which is a new one, not in
migrations/ yet, when the model has changed since the newest.
-}
type alias Plan =
    { root : Key
    , versions : List Int
    , version : Int
    }


writeMigrations : Plan -> String
writeMigrations plan =
    let
        ( rootModule, rootName ) =
            plan.root

        model =
            rootModule ++ "." ++ rootName

        decoderName =
            String.toLower (String.left 1 rootName) ++ String.dropLeft 1 rootName ++ "Decoder"

        current =
            "Codecs." ++ rootModule ++ "." ++ decoderName

        saved =
            List.member plan.version plan.versions

        older =
            if saved then
                List.filter (\version -> version < plan.version) plan.versions

            else
                []

        reads =
            if saved then
                plan.versions

            else
                [ plan.version ]

        chain from =
            List.filter (\version -> version >= from) plan.versions
                |> (\versions -> List.map2 migrationName versions (List.drop 1 versions))

        fromVersion version =
            "fromVersion" ++ String.fromInt version

        cases =
            List.map
                (\version ->
                    ( "Just " ++ String.fromInt version
                    , if version == plan.version then
                        "Decode.field \"model\" " ++ current

                      else
                        "Decode.field \"model\" " ++ fromVersion version
                    )
                )
                (List.reverse reads)
                ++ [ ( "Just other"
                     , "Decode.fail (\"Saved by version \" ++ String.fromInt other ++ "
                        ++ quote
                            (" of "
                                ++ model
                                ++ (if saved then
                                        ", and this code reads " ++ versionList reads ++ "."

                                    else if List.isEmpty plan.versions then
                                        ", and this code reads only version " ++ String.fromInt plan.version ++ "."

                                    else
                                        ", which has changed since version "
                                            ++ String.fromInt (List.maximum plan.versions |> Maybe.withDefault 0)
                                            ++ " with no new version saved, so this code reads only version "
                                            ++ String.fromInt plan.version
                                            ++ ". Run jorn codecs --new-version."
                                   )
                            )
                        ++ ")"
                     )
                   , ( "Nothing"
                     , if List.isEmpty plan.versions || (saved && plan.versions == [ 1 ] && plan.version == 1) then
                        current

                       else if saved && List.member 1 older then
                        fromVersion 1

                       else
                        "Decode.fail "
                            ++ quote
                                ("Saved before "
                                    ++ model
                                    ++ " had versions, and this code reads "
                                    ++ versionList reads
                                    ++ "."
                                )
                     )
                   ]

        fromFunctions =
            List.map
                (\version ->
                    fromVersion version
                        ++ " : Decoder "
                        ++ model
                        ++ "\n"
                        ++ fromVersion version
                        ++ " =\n    Codecs.V"
                        ++ String.fromInt version
                        ++ "."
                        ++ rootModule
                        ++ "."
                        ++ decoderName
                        ++ "\n        |> Decode.map "
                        ++ (case chain version of
                                [ one ] ->
                                    one ++ ".migrate"

                                several ->
                                    "(" ++ String.join " >> " (List.map (\name -> name ++ ".migrate") several) ++ ")"
                           )
                        ++ "\n        |> Decode.andThen asCurrent"
                )
                older

        newest =
            "V" ++ String.fromInt plan.version ++ "." ++ rootModule

        asCurrent =
            if List.isEmpty older then
                []

            else
                [ "{-| Version "
                    ++ String.fromInt plan.version
                    ++ " is "
                    ++ model
                    ++ " as it is, with the same JSON.\n-}\nasCurrent : "
                    ++ newest
                    ++ "."
                    ++ rootName
                    ++ " -> Decoder "
                    ++ model
                    ++ "\nasCurrent saved =\n    case Decode.decodeValue "
                    ++ current
                    ++ " (Codecs."
                    ++ newest
                    ++ ".encode"
                    ++ rootName
                    ++ " saved) of\n        Ok model ->\n            Decode.succeed model\n\n        Err _ ->\n            Decode.fail "
                    ++ quote ("migrations/V" ++ String.fromInt plan.version ++ " doesn't match " ++ model ++ " any more. Run jorn codecs.")
                ]

        imports =
            ([ "Codecs." ++ rootModule
             , "Json.Decode as Decode exposing (Decoder)"
             , "Json.Encode as Encode exposing (Value)"
             , rootModule
             ]
                ++ List.map (\version -> "Codecs.V" ++ String.fromInt version ++ "." ++ rootModule) older
                ++ List.concatMap chain (List.take 1 older)
                ++ (if List.isEmpty older then
                        []

                    else
                        [ newest, "Codecs." ++ newest ]
                   )
            )
                |> unique
                |> List.sort
                |> List.map (\line -> "import " ++ line ++ "\n")
                |> String.concat
    in
    "module Codecs.Migrations exposing (decoder, encode, version)\n\n{-| Generated by jorn codecs from "
        ++ model
        ++ " and its versions in migrations/.\nDon't edit it: change the types and run jorn codecs again.\n\n`encode` saves a model as `{ \"version\": "
        ++ String.fromInt plan.version
        ++ ", \"model\": ... }`, and `decoder` reads\n"
        ++ (if saved then
                "every version that migrations/ has, and migrates it to this one."

            else
                "that version, which isn't in migrations/ yet."
           )
        ++ "\n\n-}\n\n"
        ++ imports
        ++ "\n\n{-| The version of "
        ++ model
        ++ " that this code saves.\n-}\nversion : Int\nversion =\n    "
        ++ String.fromInt plan.version
        ++ "\n\n\nencode : "
        ++ model
        ++ " -> Value\nencode model =\n    Encode.object\n        [ ( \"version\", Encode.int version )\n        , ( \"model\", Codecs."
        ++ rootModule
        ++ ".encode"
        ++ rootName
        ++ " model )\n        ]\n\n\ndecoder : Decoder "
        ++ model
        ++ "\ndecoder =\n    savedVersion\n        |> Decode.andThen\n            (\\saved ->\n                case saved of\n"
        ++ String.join "\n\n" (List.map (\( pattern, body ) -> "                    " ++ pattern ++ " ->\n                        " ++ body) cases)
        ++ "\n            )\n\n\n"
        ++ String.concat (List.map (\text -> text ++ "\n\n\n") (fromFunctions ++ asCurrent))
        ++ "{-| The version in `{ \"version\": "
        ++ String.fromInt plan.version
        ++ ", \"model\": ... }`, or nothing for a model\nsaved before "
        ++ model
        ++ " had versions.\n-}\nsavedVersion : Decoder (Maybe Int)\nsavedVersion =\n    Decode.oneOf\n        [ Decode.keyValuePairs Decode.value\n            |> Decode.andThen\n                (\\pairs ->\n                    if List.sort (List.map Tuple.first pairs) == [ \"model\", \"version\" ] then\n                        Decode.map Just (Decode.field \"version\" Decode.int)\n\n                    else\n                        Decode.succeed Nothing\n                )\n        , Decode.succeed Nothing\n        ]\n"


versionList : List Int -> String
versionList versions =
    case versions of
        [ one ] ->
            "only version " ++ String.fromInt one

        _ ->
            let
                low =
                    List.minimum versions |> Maybe.withDefault 0

                high =
                    List.maximum versions |> Maybe.withDefault 0
            in
            if List.range low high == versions then
                "versions " ++ String.fromInt low ++ " to " ++ String.fromInt high

            else
                "versions " ++ String.join ", " (List.map String.fromInt (List.take (List.length versions - 1) versions)) ++ " and " ++ String.fromInt high
