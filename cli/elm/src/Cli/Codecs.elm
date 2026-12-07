module Cli.Codecs exposing
    ( Answer(..)
    , Files
    , Request
    , Source
    , Versions
    , encodeAnswer
    , generate
    )

{-| `jorn codecs`: JSON encoders and decoders for an app's own types, written
as plain Elm that the compiler checks, and TypeScript types for the same JSON.

TypeScript asks with the types to cover and the Elm files it has found so
far. Each answer is either the modules it still needs to read, or the
generated files. A module TypeScript couldn't find comes back in `missing`.

The JSON for each type:

  - Int, Float and String are numbers and strings. A Float that isn't finite
    is the string "NaN", "Infinity" or "-Infinity". A Char is a string.
  - A record is an object, by field name.
  - A custom type is an array: the constructor's name, then its arguments,
    like `["Circle", 2.5]`. Result and Order are the same.
  - A tuple is an array, and `()` is `[]`.
  - List, Array and Set are arrays. A Dict with String keys is an object, and
    any other Dict is an array of `[key, value]` pairs.
  - `Maybe a` is `null` or the value, unless the value can itself be `null`
    (a Maybe, a `Json.Encode.Value`, a type variable or a hand-written codec):
    then it's `[]` or `[value]`.
  - Time.Posix is milliseconds, and `Json.Encode.Value` is itself.

Functions, commands, subscriptions and opaque types can't be encoded, and
saying which field holds one is the generator's main job. A type whose
module exposes `encodeX` and `xDecoder` uses those instead.

-}

import Cli.ElmType exposing (Decl(..), Ty(..), declRefs, expand, fullName, lowerFirst, quote, refs, unique, wrap)
import Cli.Migrations as Migrations
import Dict exposing (Dict)
import Elm.Parser
import Elm.Syntax.Declaration as Declaration
import Elm.Syntax.Exposing as Exposing exposing (Exposing)
import Elm.Syntax.File exposing (File)
import Elm.Syntax.Module as Module
import Elm.Syntax.Node as Node exposing (Node)
import Elm.Syntax.TypeAnnotation as Annotation exposing (TypeAnnotation)
import Json.Encode as Encode exposing (Value)
import Set exposing (Set)


{-| An Elm file: the module's name, its text, and whether it comes from a
package rather than the app.
-}
type alias Source =
    { name : String
    , text : String
    , package : Bool
    }


{-| What jorn codecs is asked: the types to write codecs for, and the model
to keep versions of, if any, with whether to save a new version of it. The
sources are every Elm file read so far, and `missing` the modules that
couldn't be found.
-}
type alias Request =
    { roots : List String
    , migrations : Maybe String
    , newVersion : Bool
    , sources : List Source
    , missing : List String
    }


type Answer
    = Need (List String)
    | Generated Files


type alias Files =
    { modules : List ( String, String )
    , typescript : String
    , versions : Maybe Versions
    }


{-| The versions of the model: the one this code saves, the newest in
migrations/, the one this run saved, if any, the new files for migrations/,
and the migrations with a `Debug.todo` left in them, with how many.
-}
type alias Versions =
    { model : String
    , version : Int
    , newest : Maybe Int
    , saved : Maybe Int
    , written : List ( String, String )
    , todos : List ( String, Int )
    }


encodeAnswer : Answer -> Value
encodeAnswer answer =
    let
        files list =
            Encode.list (\( name, text ) -> Encode.object [ ( "name", Encode.string name ), ( "text", Encode.string text ) ]) list
    in
    case answer of
        Need modules ->
            Encode.object [ ( "need", Encode.list Encode.string modules ) ]

        Generated generated ->
            Encode.object
                [ ( "modules", files generated.modules )
                , ( "typescript", Encode.string generated.typescript )
                , ( "versions"
                  , case generated.versions of
                        Nothing ->
                            Encode.null

                        Just versions ->
                            Encode.object
                                [ ( "model", Encode.string versions.model )
                                , ( "version", Encode.int versions.version )
                                , ( "newest", Maybe.map Encode.int versions.newest |> Maybe.withDefault Encode.null )
                                , ( "saved", Maybe.map Encode.int versions.saved |> Maybe.withDefault Encode.null )
                                , ( "written", files versions.written )
                                , ( "todos", Encode.list (\( name, count ) -> Encode.object [ ( "name", Encode.string name ), ( "count", Encode.int count ) ]) versions.todos )
                                ]
                  )
                ]



-- PARSING


type alias Parsed =
    { name : String
    , package : Bool
    , exposing_ : Exposing
    , imports : List Import
    , types : Dict String Raw
    , order : List String
    , values : Set String
    }


type alias Import =
    { module_ : String
    , qualifier : String
    , names : Names
    }


type Names
    = Everything
    | Only (List String)


type Raw
    = RawAlias (List String) (Node TypeAnnotation)
    | RawCustom (List String) (List ( String, List (Node TypeAnnotation) ))


parse : Source -> Result String Parsed
parse source =
    case Elm.Parser.parseToFile source.text of
        Err _ ->
            Err
                ((if source.package then
                    "The package module "

                  else
                    "The module "
                 )
                    ++ source.name
                    ++ " doesn't parse. Does elm make accept it?"
                )

        Ok file ->
            Ok (fromFile source file)


fromFile : Source -> File -> Parsed
fromFile source file =
    let
        declarations =
            List.map Node.value file.declarations

        types =
            List.filterMap
                (\declaration ->
                    case declaration of
                        Declaration.AliasDeclaration alias ->
                            Just ( Node.value alias.name, RawAlias (List.map Node.value alias.generics) alias.typeAnnotation )

                        Declaration.CustomTypeDeclaration custom ->
                            Just
                                ( Node.value custom.name
                                , RawCustom (List.map Node.value custom.generics)
                                    (List.map
                                        (\constructor ->
                                            ( Node.value (Node.value constructor).name, (Node.value constructor).arguments )
                                        )
                                        custom.constructors
                                    )
                                )

                        _ ->
                            Nothing
                )
                declarations

        values =
            List.filterMap
                (\declaration ->
                    case declaration of
                        Declaration.FunctionDeclaration function ->
                            Just (Node.value (Node.value function.declaration).name)

                        _ ->
                            Nothing
                )
                declarations
    in
    { name = source.name
    , package = source.package
    , exposing_ = Module.exposingList (Node.value file.moduleDefinition)
    , imports =
        List.map
            (\node ->
                let
                    import_ =
                        Node.value node

                    moduleName =
                        String.join "." (Node.value import_.moduleName)
                in
                { module_ = moduleName
                , qualifier = Maybe.withDefault moduleName (Maybe.map (Node.value >> String.join ".") import_.moduleAlias)
                , names =
                    case Maybe.map Node.value import_.exposingList of
                        Nothing ->
                            Only []

                        Just (Exposing.All _) ->
                            Everything

                        Just (Exposing.Explicit exposed) ->
                            Only (List.filterMap (Node.value >> exposedType) exposed)
                }
            )
            file.imports
            ++ defaultImports
    , types = Dict.fromList types
    , order = List.map Tuple.first types
    , values = Set.fromList values
    }


exposedType : Exposing.TopLevelExpose -> Maybe String
exposedType expose =
    case expose of
        Exposing.TypeOrAliasExpose name ->
            Just name

        Exposing.TypeExpose exposed ->
            Just exposed.name

        _ ->
            Nothing


{-| What every module imports without saying so, as far as types go.
-}
defaultImports : List Import
defaultImports =
    [ Import "Basics" "Basics" (Only [ "Int", "Float", "Bool", "Never", "Order" ])
    , Import "List" "List" (Only [ "List" ])
    , Import "Maybe" "Maybe" (Only [ "Maybe" ])
    , Import "Result" "Result" (Only [ "Result" ])
    , Import "String" "String" (Only [ "String" ])
    , Import "Char" "Char" (Only [ "Char" ])
    , Import "Tuple" "Tuple" (Only [])
    , Import "Debug" "Debug" (Only [])
    , Import "Platform" "Platform" (Only [ "Program" ])
    , Import "Platform.Cmd" "Cmd" (Only [ "Cmd" ])
    , Import "Platform.Sub" "Sub" (Only [ "Sub" ])
    ]


exposesType : Parsed -> String -> Bool
exposesType parsed name =
    Dict.member name parsed.types
        && (case parsed.exposing_ of
                Exposing.All _ ->
                    True

                Exposing.Explicit exposed ->
                    List.any (\node -> exposedType (Node.value node) == Just name) exposed
           )


exposesConstructors : Parsed -> String -> Bool
exposesConstructors parsed name =
    case parsed.exposing_ of
        Exposing.All _ ->
            True

        Exposing.Explicit exposed ->
            List.any
                (\node ->
                    case Node.value node of
                        Exposing.TypeExpose exposedType_ ->
                            exposedType_.name == name && exposedType_.open /= Nothing

                        _ ->
                            False
                )
                exposed


exposesValue : Parsed -> String -> Bool
exposesValue parsed name =
    Set.member name parsed.values
        && (case parsed.exposing_ of
                Exposing.All _ ->
                    True

                Exposing.Explicit exposed ->
                    List.any (\node -> Node.value node == Exposing.FunctionExpose name) exposed
           )



-- TYPES


{-| A step that may have to wait for more modules, or may have found
problems.
-}
type Step a
    = Done a
    | Needs (List String)
    | Failed (List String)


map2 : (a -> b -> c) -> Step a -> Step b -> Step c
map2 f first second =
    case ( first, second ) of
        ( Done a, Done b ) ->
            Done (f a b)

        ( Failed a, Failed b ) ->
            Failed (a ++ b)

        ( Failed a, _ ) ->
            Failed a

        ( _, Failed b ) ->
            Failed b

        ( Needs a, Needs b ) ->
            Needs (a ++ b)

        ( Needs a, _ ) ->
            Needs a

        ( _, Needs b ) ->
            Needs b


combine : List (Step a) -> Step (List a)
combine =
    List.foldr (map2 (::)) (Done [])


type alias Env =
    { modules : Dict String Parsed
    , missing : Set String
    }


{-| The types Jorn encodes itself, by module and name.
-}
builtins : Set ( String, String )
builtins =
    Set.fromList
        [ ( "Basics", "Int" )
        , ( "Basics", "Float" )
        , ( "Basics", "Bool" )
        , ( "Basics", "Never" )
        , ( "Basics", "Order" )
        , ( "String", "String" )
        , ( "Char", "Char" )
        , ( "Maybe", "Maybe" )
        , ( "List", "List" )
        , ( "Result", "Result" )
        , ( "Array", "Array" )
        , ( "Dict", "Dict" )
        , ( "Set", "Set" )
        , ( "Json.Encode", "Value" )
        , ( "Json.Decode", "Value" )
        , ( "Time", "Posix" )
        ]


{-| Types that are never data, and why.
-}
notData : Dict ( String, String ) String
notData =
    Dict.fromList
        [ ( ( "Platform.Cmd", "Cmd" ), "a command" )
        , ( ( "Platform.Sub", "Sub" ), "a subscription" )
        , ( ( "Platform", "Program" ), "a program" )
        , ( ( "Platform", "Task" ), "a task" )
        , ( ( "Task", "Task" ), "a task" )
        , ( ( "Json.Decode", "Decoder" ), "a decoder" )
        , ( ( "Html", "Html" ), "a view" )
        , ( ( "VirtualDom", "Node" ), "a view" )
        , ( ( "Jorn.Element", "Element" ), "a view" )
        , ( ( "Jorn.Attribute", "Attribute" ), "an attribute" )
        , ( ( "Jorn.Effect", "Effect" ), "an effect" )
        ]


{-| Which module a type name in a module refers to.
-}
resolve : Env -> Parsed -> ( List String, String ) -> Step ( String, String )
resolve env parsed ( qualifier, name ) =
    if List.isEmpty qualifier then
        if Dict.member name parsed.types then
            Done ( parsed.name, name )

        else
            case List.filter (\import_ -> named import_ name) parsed.imports of
                import_ :: _ ->
                    Done ( import_.module_, name )

                [] ->
                    fromAny env (List.filter (\import_ -> import_.names == Everything) parsed.imports) name

    else
        let
            given =
                String.join "." qualifier
        in
        case List.filter (\import_ -> import_.qualifier == given) parsed.imports of
            [ import_ ] ->
                Done ( import_.module_, name )

            [] ->
                Failed [ parsed.name ++ " refers to " ++ given ++ "." ++ name ++ ", but doesn't import " ++ given ++ "." ]

            several ->
                fromAny env several name


named : Import -> String -> Bool
named import_ name =
    case import_.names of
        Only names ->
            List.member name names

        Everything ->
            False


{-| The type from whichever of these imports exposes it, once they've all
been read.
-}
fromAny : Env -> List Import -> String -> Step ( String, String )
fromAny env imports name =
    let
        unread =
            List.filter (\import_ -> not (Dict.member import_.module_ env.modules) && not (Set.member import_.module_ env.missing)) imports
                |> List.map .module_
    in
    if not (List.isEmpty unread) then
        Needs unread

    else
        case
            List.filter
                (\import_ ->
                    Maybe.map (\module_ -> exposesType module_ name) (Dict.get import_.module_ env.modules)
                        |> Maybe.withDefault False
                )
                imports
        of
            import_ :: _ ->
                Done ( import_.module_, name )

            [] ->
                Failed [ "Can't find the type " ++ name ++ "." ]


convert : Env -> Parsed -> String -> Node TypeAnnotation -> Step Ty
convert env parsed path node =
    case Node.value node of
        Annotation.GenericType name ->
            Done (Var name)

        Annotation.Unit ->
            Done (Tuple [])

        Annotation.Tupled items ->
            combine (List.map (convert env parsed path) items) |> mapStep Tuple

        Annotation.Record fields ->
            combine
                (List.map
                    (\field ->
                        let
                            ( fieldName, fieldType ) =
                                Node.value field
                        in
                        convert env parsed (path ++ " → ." ++ Node.value fieldName) fieldType
                            |> mapStep (Tuple.pair (Node.value fieldName))
                    )
                    fields
                )
                |> mapStep Record

        Annotation.GenericRecord _ _ ->
            Failed [ path ++ " is an extensible record, which can't be encoded. Use a record with all its fields." ]

        Annotation.FunctionTypeAnnotation _ _ ->
            Failed [ path ++ " is a function, and functions can't be encoded. Keep data in the model, and make functions from it where they're needed." ]

        Annotation.Typed name args ->
            map2 Ref
                (resolve env parsed (Node.value name))
                (combine (List.map (convert env parsed path) args))


mapStep : (a -> b) -> Step a -> Step b
mapStep f step =
    case step of
        Done a ->
            Done (f a)

        Needs modules ->
            Needs modules

        Failed problems ->
            Failed problems


{-| Every type a type refers to, with the fields that lead to it.
-}
located : String -> Ty -> List ( ( String, String ), String )
located where_ ty =
    case ty of
        Var _ ->
            []

        Ref key args ->
            ( key, where_ ) :: List.concatMap (located where_) args

        Record fields ->
            List.concatMap (\( field, fieldTy ) -> located (where_ ++ " → ." ++ field) fieldTy) fields

        Tuple items ->
            List.concatMap (located where_) items


{-| Read one type's declaration.
-}
readDecl : Env -> ( String, String ) -> String -> Step Decl
readDecl env ( moduleName, name ) path =
    case Dict.get moduleName env.modules of
        Nothing ->
            if Set.member moduleName env.missing then
                Failed [ path ++ ": there's no module " ++ moduleName ++ " in the app's source directories or its packages. If it's a package's, run elm make once so Elm downloads it." ]

            else
                Needs [ moduleName ]

        Just parsed ->
            case Dict.get name parsed.types of
                Nothing ->
                    Failed [ path ++ ": " ++ moduleName ++ " has no type " ++ name ++ "." ]

                Just raw ->
                    let
                        generics =
                            case raw of
                                RawAlias names _ ->
                                    names

                                RawCustom names _ ->
                                    names
                    in
                    if not (exposesType parsed name) then
                        Failed [ path ++ ": " ++ moduleName ++ " doesn't expose " ++ name ++ ". Expose it so the generated codecs can name it." ]

                    else if exposesValue parsed ("encode" ++ name) && exposesValue parsed (lowerFirst name ++ "Decoder") then
                        Done (Manual generics)

                    else
                        case raw of
                            RawAlias _ body ->
                                convert env parsed path body |> mapStep (Alias generics)

                            RawCustom _ constructors ->
                                if exposesConstructors parsed name then
                                    combine
                                        (List.map
                                            (\( constructor, args ) ->
                                                combine (List.map (convert env parsed (path ++ " → " ++ constructor)) args)
                                                    |> mapStep (Tuple.pair constructor)
                                            )
                                            constructors
                                        )
                                        |> mapStep (Custom generics)

                                else
                                    Failed
                                        [ path
                                            ++ ": "
                                            ++ moduleName
                                            ++ " doesn't expose the constructors of "
                                            ++ name
                                            ++ ". Expose them with "
                                            ++ name
                                            ++ "(..), or have "
                                            ++ moduleName
                                            ++ " expose encode"
                                            ++ name
                                            ++ " and "
                                            ++ lowerFirst name
                                            ++ "Decoder of its own."
                                        ]


{-| Read every type the roots reach.
-}
collect : Env -> List ( ( String, String ), String ) -> Dict ( String, String ) Decl -> List String -> List String -> Step (Dict ( String, String ) Decl)
collect env queue found needs problems =
    case queue of
        [] ->
            if not (List.isEmpty problems) then
                Failed problems

            else if not (List.isEmpty needs) then
                Needs needs

            else
                Done found

        ( key, path ) :: rest ->
            if Dict.member key found || Set.member key builtins then
                collect env rest found needs problems

            else
                case Dict.get key notData of
                    Just what ->
                        collect env rest found needs (problems ++ [ path ++ " is " ++ what ++ ", which can't be encoded." ])

                    Nothing ->
                        case readDecl env key path of
                            Done decl ->
                                let
                                    reached =
                                        case decl of
                                            Alias _ body ->
                                                located "" body

                                            Custom _ constructors ->
                                                List.concatMap (\( constructor, args ) -> List.concatMap (located (" → " ++ constructor)) args) constructors

                                            Manual _ ->
                                                []
                                in
                                collect env
                                    (rest ++ List.map (\( ref, where_ ) -> ( ref, path ++ where_ ++ " → " ++ fullName ref )) reached)
                                    (Dict.insert key decl found)
                                    needs
                                    problems

                            Needs more ->
                                collect env rest found (needs ++ more) problems

                            Failed more ->
                                collect env rest found needs (problems ++ more)


{-| The types each root stands for: every exposed type of a module, or one
type, as `Module.Type`.
-}
rootTypes : Env -> String -> Step (List ( String, String ))
rootTypes env root =
    case Dict.get root env.modules of
        Just parsed ->
            Done (List.filter (exposesType parsed) parsed.order |> List.map (Tuple.pair root))

        Nothing ->
            let
                parts =
                    String.split "." root

                moduleName =
                    String.join "." (List.take (List.length parts - 1) parts)

                typeName =
                    List.drop (List.length parts - 1) parts |> String.concat
            in
            if not (Set.member root env.missing) then
                Needs [ root ]

            else if moduleName == "" || Set.member moduleName env.missing then
                Failed
                    [ "There's no module "
                        ++ root
                        ++ (if moduleName == "" then
                                ""

                            else
                                ", and no module " ++ moduleName ++ " for a type " ++ typeName
                           )
                        ++ "."
                    ]

            else if Dict.member moduleName env.modules then
                Done [ ( moduleName, typeName ) ]

            else
                Needs [ moduleName ]


{-| Generate codecs for the roots from the sources read so far, or say which
modules to read next.
-}
generate : Request -> Result String Answer
generate request =
    let
        parsedAll =
            List.foldr
                (\source -> Result.map2 (\parsed rest -> Dict.insert parsed.name parsed rest) (parse source))
                (Ok Dict.empty)
                request.sources
    in
    case ( parsedAll, modelKey request.migrations ) of
        ( Err problem, _ ) ->
            Err problem

        ( _, Err problem ) ->
            Err problem

        ( Ok modules, Ok model ) ->
            let
                env =
                    { modules = modules, missing = Set.fromList request.missing }

                versions =
                    case model of
                        Just ( rootModule, _ ) ->
                            Dict.keys modules
                                |> List.filterMap Migrations.frozenVersion
                                |> List.filter (\( _, original ) -> original == rootModule)
                                |> List.map Tuple.first
                                |> List.sort

                        Nothing ->
                            []

                modelRoots =
                    case model of
                        Just root ->
                            root :: List.map (\version -> versionOf version root) versions

                        Nothing ->
                            []
            in
            if List.isEmpty request.roots && model == Nothing then
                Err "jorn codecs needs types to write codecs for, like jorn codecs Main.Model, or \"codecs\": [\"Main.Model\"] in the jorn section of package.json."

            else
                case combine (List.map (rootTypes env) request.roots) of
                    Needs more ->
                        Ok (Need (unique more))

                    Failed problems ->
                        Err (String.join "\n\n" problems)

                    Done keys ->
                        case collect env (List.map (\key -> ( key, fullName key )) (List.concat keys ++ modelRoots)) Dict.empty [] [] of
                            Needs more ->
                                Ok (Need (unique more))

                            Failed problems ->
                                Err (String.join "\n\n" (unique problems))

                            Done found ->
                                case model of
                                    Nothing ->
                                        let
                                            codecs =
                                                write modules found Nothing
                                        in
                                        Ok (Generated { modules = codecs.modules, typescript = codecs.typescript, versions = Nothing })

                                    Just root ->
                                        withVersions request env root versions found


{-| The model to keep versions of, which has to be a type.
-}
modelKey : Maybe String -> Result String (Maybe ( String, String ))
modelKey given =
    case given of
        Nothing ->
            Ok Nothing

        Just name ->
            let
                parts =
                    String.split "." name

                typeName =
                    List.drop (List.length parts - 1) parts |> String.concat
            in
            if List.length parts < 2 || String.toUpper (String.left 1 typeName) /= String.left 1 typeName || String.left 1 typeName == "" then
                Err ("jorn codecs keeps versions of a type, like Types.Model, and " ++ name ++ " isn't one.")

            else
                Ok (Just ( String.join "." (List.take (List.length parts - 1) parts), typeName ))


versionOf : Int -> ( String, String ) -> ( String, String )
versionOf version ( moduleName, name ) =
    ( "V" ++ String.fromInt version ++ "." ++ moduleName, name )


{-| The versions of the model in migrations/: whether it has changed since
the newest, saving a new one if asked, and the migrations between them.
-}
withVersions : Request -> Env -> ( String, String ) -> List Int -> Dict ( String, String ) Decl -> Result String Answer
withVersions request env root versions found =
    let
        model =
            fullName root

        current moduleName =
            Dict.get moduleName env.modules
                |> Maybe.map (\parsed -> not parsed.package && Migrations.frozenVersion moduleName == Nothing)
                |> Maybe.withDefault False

        order moduleName =
            Dict.get moduleName env.modules |> Maybe.map .order |> Maybe.withDefault []

        shapeOf version =
            let
                versionPrefix =
                    "V" ++ String.fromInt version ++ "."
            in
            Migrations.shape (String.startsWith versionPrefix) (String.dropLeft (String.length versionPrefix)) found (versionOf version root)

        newest =
            List.maximum versions

        changed =
            case newest of
                Nothing ->
                    True

                Just version ->
                    Migrations.shape current identity found root /= shapeOf version
    in
    case Dict.get root found of
        Just (Manual _) ->
            Err (model ++ " has an encoder and a decoder of its own, so jorn codecs can't keep versions of it. Keep versions of a type it can write codecs for.")

        Just (Alias (_ :: _) _) ->
            Err (model ++ " takes type variables, so it can't be a model to keep versions of.")

        Just (Custom (_ :: _) _) ->
            Err (model ++ " takes type variables, so it can't be a model to keep versions of.")

        _ ->
            if changed && request.newVersion then
                let
                    version =
                        Maybe.withDefault 0 newest + 1

                    frozen =
                        Migrations.freeze version current order found root

                    parsedFrozen =
                        List.foldr
                            (\( name, text ) -> Result.map2 (\parsed rest -> Dict.insert parsed.name parsed rest) (parse { name = name, text = text, package = False }))
                            (Ok env.modules)
                            frozen
                in
                case parsedFrozen of
                    Err problem ->
                        Err ("jorn codecs couldn't read its own copy of " ++ model ++ ". This is a bug in jorn codecs: " ++ problem)

                    Ok modules ->
                        case collect { env | modules = modules } [ ( versionOf version root, fullName (versionOf version root) ) ] found [] [] of
                            Needs more ->
                                Ok (Need (unique more))

                            Failed problems ->
                                Err (String.join "\n\n" (unique problems))

                            Done withFrozen ->
                                if Migrations.shape current identity withFrozen root /= Migrations.shape (String.startsWith ("V" ++ String.fromInt version ++ ".")) (String.dropLeft (String.length ("V" ++ String.fromInt version ++ "."))) withFrozen (versionOf version root) then
                                    Err ("jorn codecs's copy of " ++ model ++ " as version " ++ String.fromInt version ++ " doesn't match it. This is a bug in jorn codecs.")

                                else
                                    finish request
                                        modules
                                        withFrozen
                                        root
                                        { model = model
                                        , version = version
                                        , newest = Just version
                                        , saved = Just version
                                        , written =
                                            frozen
                                                ++ (case newest of
                                                        Just previous ->
                                                            -- A migration that's there already is
                                                            -- the app's, and stays as it is.
                                                            if Dict.member (Migrations.migrationName previous version) env.modules then
                                                                []

                                                            else
                                                                [ Migrations.scaffold withFrozen previous version root ]

                                                        Nothing ->
                                                            []
                                                   )
                                        , todos = []
                                        }
                                        (versions ++ [ version ])

            else
                finish request
                    env.modules
                    found
                    root
                    { model = model
                    , version =
                        if changed then
                            Maybe.withDefault 0 newest + 1

                        else
                            Maybe.withDefault 0 newest
                    , newest = newest
                    , saved = Nothing
                    , written = []
                    , todos = []
                    }
                    versions


{-| The codecs, Codecs.Migrations, and the migrations' `Debug.todo` count,
once every version the model has is known.
-}
finish : Request -> Dict String Parsed -> Dict ( String, String ) Decl -> ( String, String ) -> Versions -> List Int -> Result String Answer
finish request modules found root versions saved =
    let
        texts =
            Dict.fromList (List.map (\source -> ( source.name, source.text )) request.sources ++ versions.written)

        steps =
            List.map2 Migrations.migrationName saved (List.drop 1 saved)

        missingSteps =
            List.filter (\name -> not (Dict.member name texts)) steps

        codecs =
            write modules found (Just Migrations.frozenVersion)
    in
    if List.member "Codecs.Migrations" (List.map Tuple.first codecs.modules) then
        Err "jorn codecs writes Codecs.Migrations for the versions of the model, and the app's module Migrations needs that name for its codecs. Rename the module."

    else if List.member versions.version saved && not (List.isEmpty missingSteps) then
        -- Until the model is saved as a new version, after it's changed,
        -- the migrations aren't used.
        Err
            (String.join "\n\n"
                (List.map
                    (\name ->
                        "There's no migration "
                            ++ name
                            ++ " in migrations/, to turn a model saved by one version of "
                            ++ versions.model
                            ++ " into the next. Write one with migrate : "
                            ++ stepTypes name root
                            ++ ", or delete the older version from migrations/ so it isn't read any more."
                    )
                    missingSteps
                )
            )

    else
        Ok
            (Generated
                { modules = codecs.modules ++ [ ( "Codecs.Migrations", Migrations.writeMigrations { root = root, versions = saved, version = versions.version } ) ]
                , typescript = codecs.typescript
                , versions = Just { versions | todos = todoCounts texts steps }
                }
            )


todoCounts : Dict String String -> List String -> List ( String, Int )
todoCounts texts steps =
    List.filterMap
        (\name ->
            Dict.get name texts
                |> Maybe.andThen Migrations.countTodos
                |> Maybe.andThen
                    (\count ->
                        if count > 0 then
                            Just ( name, count )

                        else
                            Nothing
                    )
        )
        steps


{-| The type of a migration's `migrate`, from its name, like
`V1.Types.Model -> V2.Types.Model` for V1ToV2.
-}
stepTypes : String -> ( String, String ) -> String
stepTypes name ( moduleName, typeName ) =
    case String.split "To" name of
        [ from, to ] ->
            from ++ "." ++ moduleName ++ "." ++ typeName ++ " -> " ++ to ++ "." ++ moduleName ++ "." ++ typeName

        _ ->
            name



-- WRITING ELM


type alias Ctx =
    { found : Dict ( String, String ) Decl
    , current : String
    , self : ( String, String )
    }


write : Dict String Parsed -> Dict ( String, String ) Decl -> Maybe (String -> Maybe ( Int, String )) -> { modules : List ( String, String ), typescript : String }
write modules found frozen =
    let
        ordered moduleName =
            Dict.get moduleName modules
                |> Maybe.map .order
                |> Maybe.withDefault []
                |> List.filterMap
                    (\name ->
                        case Dict.get ( moduleName, name ) found of
                            Just (Manual _) ->
                                Nothing

                            Just decl ->
                                Just ( name, decl )

                            Nothing ->
                                Nothing
                    )

        owners =
            List.filter (\moduleName -> not (List.isEmpty (ordered moduleName))) (Dict.keys modules)
    in
    { modules = List.map (\moduleName -> ( "Codecs." ++ moduleName, writeModule found moduleName (ordered moduleName) )) owners
    , typescript =
        writeTypeScript found
            (case frozen of
                -- The versions of a model in migrations/ are only for
                -- reading old models, in Elm.
                Just versionOfModule ->
                    List.filter (\moduleName -> versionOfModule moduleName == Nothing) owners

                Nothing ->
                    owners
            )
            ordered
    }


{-| The types of its own module a declaration refers to.
-}
edges : Dict ( String, String ) Decl -> ( String, String ) -> List ( String, String )
edges found key =
    declRefsOf found key |> List.filter (\( moduleName, _ ) -> moduleName == Tuple.first key)


declRefsOf : Dict ( String, String ) Decl -> ( String, String ) -> List ( String, String )
declRefsOf found key =
    Dict.get key found |> Maybe.map declRefs |> Maybe.withDefault []


reaches : Dict ( String, String ) Decl -> ( String, String ) -> ( String, String ) -> Bool
reaches found from to =
    let
        go seen frontier =
            case frontier of
                [] ->
                    False

                next :: rest ->
                    if next == to then
                        True

                    else if Set.member next seen then
                        go seen rest

                    else
                        go (Set.insert next seen) (rest ++ edges found next)
    in
    go Set.empty (edges found from)


writeModule : Dict ( String, String ) Decl -> String -> List ( String, Decl ) -> String
writeModule found moduleName decls =
    let
        functions =
            List.concatMap
                (\( name, decl ) ->
                    let
                        ctx =
                            { found = found, current = moduleName, self = ( moduleName, name ) }
                    in
                    [ writeEncoder ctx name decl, writeDecoder ctx name decl ]
                )
                decls

        used =
            usedHelpers functions

        referenced =
            List.concatMap (\( name, _ ) -> declRefsOf found ( moduleName, name )) decls
                |> List.filterMap
                    (\key ->
                        case Dict.get key found of
                            Just (Manual _) ->
                                Just (Tuple.first key)

                            Just _ ->
                                if Tuple.first key == moduleName then
                                    Nothing

                                else
                                    Just ("Codecs." ++ Tuple.first key)

                            Nothing ->
                                Nothing
                    )

        imports =
            unique
                ([ moduleName, "Json.Decode as Decode exposing (Decoder)", "Json.Encode as Encode exposing (Value)" ]
                    ++ List.concatMap .imports used
                    ++ referenced
                )
                |> List.sort
                |> List.map (\line -> "import " ++ line)

        exposed =
            List.concatMap (\( name, _ ) -> [ "encode" ++ name, lowerFirst name ++ "Decoder" ]) decls
    in
    "module Codecs."
        ++ moduleName
        ++ " exposing ("
        ++ String.join ", " (List.sort exposed)
        ++ ")\n\n{-| Generated by jorn codecs from the types in "
        ++ moduleName
        ++ ". Don't edit it: change the types and run jorn codecs again.\n-}\n\n"
        ++ String.join "\n" imports
        ++ "\n\n\n"
        ++ String.join "\n\n\n" (functions ++ List.map .text used)
        ++ "\n"


{-| The helpers some generated code uses, and the helpers those use.
-}
usedHelpers : List String -> List Helper
usedHelpers code =
    let
        grow texts =
            let
                found =
                    List.filter (\helper -> List.any (String.contains helper.name) texts) helpers
            in
            if List.length found == List.length (List.filter (\helper -> List.any (String.contains helper.name) (texts ++ List.map .text found)) helpers) then
                found

            else
                grow (texts ++ List.map .text found)
    in
    grow code


annotated : String -> List String -> String
annotated qualified generics =
    if List.isEmpty generics then
        qualified

    else
        "(" ++ qualified ++ String.concat (List.map (\name -> " " ++ name) generics) ++ ")"


writeEncoder : Ctx -> String -> Decl -> String
writeEncoder ctx name decl =
    let
        header generics =
            "encode"
                ++ name
                ++ " : "
                ++ String.concat (List.map (\var -> "(" ++ var ++ " -> Value) -> ") generics)
                ++ ctx.current
                ++ "."
                ++ name
                ++ String.concat (List.map (\var -> " " ++ var) generics)
                ++ " -> Value\nencode"
                ++ name
                ++ String.concat (List.map (\var -> " encode_" ++ var) generics)
                ++ " value =\n    "
    in
    case decl of
        Alias generics (Record fields) ->
            header generics
                ++ (case fields of
                        [] ->
                            "Encode.object []"

                        _ ->
                            "Encode.object\n        [ "
                                ++ String.join "\n        , " (List.map (\( field, ty ) -> "( " ++ quote field ++ ", " ++ encApply ctx 1 ty ("value." ++ field) ++ " )") fields)
                                ++ "\n        ]"
                   )

        Alias generics body ->
            header generics ++ encApply ctx 1 body "value"

        Custom generics constructors ->
            header generics
                ++ "case value of\n"
                ++ String.join "\n\n"
                    (List.map
                        (\( constructor, args ) ->
                            let
                                vars =
                                    List.indexedMap (\i _ -> "a" ++ String.fromInt i) args
                            in
                            "        "
                                ++ ctx.current
                                ++ "."
                                ++ constructor
                                ++ String.concat (List.map (\var -> " " ++ var) vars)
                                ++ " ->\n            Encode.list identity [ "
                                ++ String.join ", " (("Encode.string " ++ quote constructor) :: List.map2 (\var ty -> encApply ctx 1 ty var) vars args)
                                ++ " ]"
                        )
                        constructors
                    )

        Manual _ ->
            ""


writeDecoder : Ctx -> String -> Decl -> String
writeDecoder ctx name decl =
    let
        decoderName =
            lowerFirst name ++ "Decoder"

        header generics =
            decoderName
                ++ " : "
                ++ String.concat (List.map (\var -> "Decoder " ++ var ++ " -> ") generics)
                ++ "Decoder "
                ++ annotated (ctx.current ++ "." ++ name) generics
                ++ "\n"
                ++ decoderName
                ++ String.concat (List.map (\var -> " decoder_" ++ var) generics)
                ++ " =\n    "

        applied pieces indent =
            String.concat (List.map (\piece -> "\n" ++ indent ++ "|> andMap " ++ piece) pieces)
    in
    case decl of
        Alias generics (Record fields) ->
            header generics
                ++ "Decode.succeed "
                ++ ctx.current
                ++ "."
                ++ name
                ++ applied (List.map (\( field, ty ) -> "(Decode.field " ++ quote field ++ " " ++ decFn ctx 1 ty ++ ")") fields) "        "

        Alias generics body ->
            header generics ++ decExpr ctx 1 body

        Custom generics constructors ->
            header generics
                ++ "Decode.index 0 Decode.string\n        |> Decode.andThen\n            (\\tag ->\n                case tag of\n"
                ++ String.concat
                    (List.map
                        (\( constructor, args ) ->
                            "                    "
                                ++ quote constructor
                                ++ " ->\n                        Decode.succeed "
                                ++ ctx.current
                                ++ "."
                                ++ constructor
                                ++ applied (List.indexedMap (\i ty -> "(Decode.index " ++ String.fromInt (i + 1) ++ " " ++ decFn ctx 1 ty ++ ")") args) "                            "
                                ++ "\n\n"
                        )
                        constructors
                    )
                ++ "                    _ ->\n                        Decode.fail ("
                ++ quote (ctx.current ++ "." ++ name ++ " has no constructor ")
                ++ " ++ tag)\n            )"

        Manual _ ->
            ""


apply : List String -> String
apply pieces =
    String.join " " pieces


{-| A value encoded, for a value that's a name or a field.
-}
encApply : Ctx -> Int -> Ty -> String -> String
encApply ctx depth ty arg =
    case ty of
        Record [] ->
            "Encode.object []"

        Record fields ->
            "Encode.object [ "
                ++ String.join ", " (List.map (\( field, fieldTy ) -> "( " ++ quote field ++ ", " ++ encApply ctx depth fieldTy (arg ++ "." ++ field) ++ " )") fields)
                ++ " ]"

        _ ->
            encExpr ctx depth ty ++ " " ++ arg


encFn : Ctx -> Int -> Ty -> String
encFn ctx depth ty =
    wrap (encExpr ctx depth ty)


{-| A function that encodes the type.
-}
encExpr : Ctx -> Int -> Ty -> String
encExpr ctx depth ty =
    case ty of
        Var name ->
            "encode_" ++ name

        Record _ ->
            let
                var =
                    "v" ++ String.fromInt depth
            in
            "\\" ++ var ++ " -> " ++ encApply ctx (depth + 1) ty var

        Tuple [] ->
            "unitToJson"

        Tuple [ a, b ] ->
            apply [ "tuple2ToJson", encFn ctx depth a, encFn ctx depth b ]

        Tuple items ->
            apply ("tuple3ToJson" :: List.map (encFn ctx depth) items)

        Ref key args ->
            case ( key, args ) of
                ( ( "Basics", "Int" ), _ ) ->
                    "Encode.int"

                ( ( "Basics", "Float" ), _ ) ->
                    "floatToJson"

                ( ( "Basics", "Bool" ), _ ) ->
                    "Encode.bool"

                ( ( "Basics", "Never" ), _ ) ->
                    "never"

                ( ( "Basics", "Order" ), _ ) ->
                    "orderToJson"

                ( ( "String", "String" ), _ ) ->
                    "Encode.string"

                ( ( "Char", "Char" ), _ ) ->
                    "charToJson"

                ( ( "Maybe", "Maybe" ), [ a ] ) ->
                    if nullable ctx.found a then
                        apply [ "maybeToArray", encFn ctx depth a ]

                    else
                        apply [ "maybeToJson", encFn ctx depth a ]

                ( ( "List", "List" ), [ a ] ) ->
                    apply [ "Encode.list", encFn ctx depth a ]

                ( ( "Array", "Array" ), [ a ] ) ->
                    apply [ "Encode.array", encFn ctx depth a ]

                ( ( "Set", "Set" ), [ a ] ) ->
                    apply [ "setToJson", encFn ctx depth a ]

                ( ( "Dict", "Dict" ), [ k, v ] ) ->
                    if isString ctx.found k then
                        apply [ "Encode.dict identity", encFn ctx depth v ]

                    else
                        apply [ "dictToPairs", encFn ctx depth k, encFn ctx depth v ]

                ( ( "Result", "Result" ), [ e, a ] ) ->
                    apply [ "resultToJson", encFn ctx depth e, encFn ctx depth a ]

                ( ( "Json.Encode", "Value" ), _ ) ->
                    "identity"

                ( ( "Json.Decode", "Value" ), _ ) ->
                    "identity"

                ( ( "Time", "Posix" ), _ ) ->
                    "posixToJson"

                ( ( moduleName, name ), _ ) ->
                    let
                        function =
                            case Dict.get key ctx.found of
                                Just (Manual _) ->
                                    moduleName ++ ".encode" ++ name

                                _ ->
                                    if moduleName == ctx.current then
                                        "encode" ++ name

                                    else
                                        "Codecs." ++ moduleName ++ ".encode" ++ name
                    in
                    apply (function :: List.map (encFn ctx depth) args)


decFn : Ctx -> Int -> Ty -> String
decFn ctx depth ty =
    wrap (decExpr ctx depth ty)


{-| A decoder for the type.
-}
decExpr : Ctx -> Int -> Ty -> String
decExpr ctx depth ty =
    case ty of
        Var name ->
            "decoder_" ++ name

        Record [] ->
            "Decode.succeed {}"

        Record fields ->
            let
                vars =
                    List.indexedMap (\i _ -> "r" ++ String.fromInt depth ++ "_" ++ String.fromInt i) fields
            in
            "Decode.succeed (\\"
                ++ String.join " " vars
                ++ " -> { "
                ++ String.join ", " (List.map2 (\( field, _ ) var -> field ++ " = " ++ var) fields vars)
                ++ " })"
                ++ String.concat (List.map (\( field, fieldTy ) -> " |> andMap (Decode.field " ++ quote field ++ " " ++ decFn ctx (depth + 1) fieldTy ++ ")") fields)

        Tuple [] ->
            "Decode.succeed ()"

        Tuple [ a, b ] ->
            apply [ "tuple2FromJson", decFn ctx depth a, decFn ctx depth b ]

        Tuple items ->
            apply ("tuple3FromJson" :: List.map (decFn ctx depth) items)

        Ref key args ->
            case ( key, args ) of
                ( ( "Basics", "Int" ), _ ) ->
                    "Decode.int"

                ( ( "Basics", "Float" ), _ ) ->
                    "floatFromJson"

                ( ( "Basics", "Bool" ), _ ) ->
                    "Decode.bool"

                ( ( "Basics", "Never" ), _ ) ->
                    "neverFromJson"

                ( ( "Basics", "Order" ), _ ) ->
                    "orderFromJson"

                ( ( "String", "String" ), _ ) ->
                    "Decode.string"

                ( ( "Char", "Char" ), _ ) ->
                    "charFromJson"

                ( ( "Maybe", "Maybe" ), [ a ] ) ->
                    if nullable ctx.found a then
                        apply [ "maybeFromArray", decFn ctx depth a ]

                    else
                        apply [ "Decode.nullable", decFn ctx depth a ]

                ( ( "List", "List" ), [ a ] ) ->
                    apply [ "Decode.list", decFn ctx depth a ]

                ( ( "Array", "Array" ), [ a ] ) ->
                    apply [ "Decode.array", decFn ctx depth a ]

                ( ( "Set", "Set" ), [ a ] ) ->
                    apply [ "setFromJson", decFn ctx depth a ]

                ( ( "Dict", "Dict" ), [ k, v ] ) ->
                    if isString ctx.found k then
                        apply [ "Decode.dict", decFn ctx depth v ]

                    else
                        apply [ "dictFromPairs", decFn ctx depth k, decFn ctx depth v ]

                ( ( "Result", "Result" ), [ e, a ] ) ->
                    apply [ "resultFromJson", decFn ctx depth e, decFn ctx depth a ]

                ( ( "Json.Encode", "Value" ), _ ) ->
                    "Decode.value"

                ( ( "Json.Decode", "Value" ), _ ) ->
                    "Decode.value"

                ( ( "Time", "Posix" ), _ ) ->
                    "posixFromJson"

                ( ( moduleName, name ), _ ) ->
                    let
                        function =
                            case Dict.get key ctx.found of
                                Just (Manual _) ->
                                    moduleName ++ "." ++ lowerFirst name ++ "Decoder"

                                _ ->
                                    if moduleName == ctx.current then
                                        lowerFirst name ++ "Decoder"

                                    else
                                        "Codecs." ++ moduleName ++ "." ++ lowerFirst name ++ "Decoder"

                        call =
                            apply (function :: List.map (decFn ctx depth) args)
                    in
                    if moduleName == ctx.current && (key == ctx.self || reaches ctx.found key ctx.self) then
                        "Decode.lazy (\\_ -> " ++ call ++ ")"

                    else
                        call


{-| Whether a type's JSON can be `null`, so that a Maybe of it needs the
array form.
-}
nullable : Dict ( String, String ) Decl -> Ty -> Bool
nullable found ty =
    case expand found ty of
        Var _ ->
            True

        Ref ( "Maybe", "Maybe" ) _ ->
            True

        Ref ( "Json.Encode", "Value" ) _ ->
            True

        Ref ( "Json.Decode", "Value" ) _ ->
            True

        Ref key _ ->
            case Dict.get key found of
                Just (Manual _) ->
                    True

                _ ->
                    False

        _ ->
            False


{-| Whether a Dict key is a String, so the Dict can be an object.
-}
isString : Dict ( String, String ) Decl -> Ty -> Bool
isString found ty =
    expand found ty == Ref ( "String", "String" ) []



-- HELPERS


type alias Helper =
    { name : String
    , imports : List String
    , text : String
    }


helpers : List Helper
helpers =
    [ Helper "andMap" [] """andMap : Decoder a -> Decoder (a -> b) -> Decoder b
andMap =
    Decode.map2 (|>)"""
    , Helper "floatToJson" [] """floatToJson : Float -> Value
floatToJson number =
    if isNaN number then
        Encode.string "NaN"

    else if isInfinite number && number > 0 then
        Encode.string "Infinity"

    else if isInfinite number then
        Encode.string "-Infinity"

    else
        Encode.float number"""
    , Helper "floatFromJson" [] """floatFromJson : Decoder Float
floatFromJson =
    Decode.oneOf
        [ Decode.float
        , Decode.map (\\_ -> 0 / 0) (exactly "NaN")
        , Decode.map (\\_ -> 1 / 0) (exactly "Infinity")
        , Decode.map (\\_ -> -1 / 0) (exactly "-Infinity")
        ]"""
    , Helper "exactly" [] """exactly : String -> Decoder ()
exactly expected =
    Decode.string
        |> Decode.andThen
            (\\text ->
                if text == expected then
                    Decode.succeed ()

                else
                    Decode.fail ("Expected " ++ expected)
            )"""
    , Helper "charToJson" [] """charToJson : Char -> Value
charToJson char =
    Encode.string (String.fromChar char)"""
    , Helper "charFromJson" [] """charFromJson : Decoder Char
charFromJson =
    Decode.string
        |> Decode.andThen
            (\\text ->
                case String.uncons text of
                    Just ( char, "" ) ->
                        Decode.succeed char

                    _ ->
                        Decode.fail "Expected one character"
            )"""
    , Helper "neverFromJson" [] """neverFromJson : Decoder Never
neverFromJson =
    Decode.fail "There are no values of type Never\""""
    , Helper "orderToJson" [] """orderToJson : Order -> Value
orderToJson order =
    case order of
        LT ->
            Encode.list Encode.string [ "LT" ]

        EQ ->
            Encode.list Encode.string [ "EQ" ]

        GT ->
            Encode.list Encode.string [ "GT" ]"""
    , Helper "orderFromJson" [] """orderFromJson : Decoder Order
orderFromJson =
    Decode.index 0 Decode.string
        |> Decode.andThen
            (\\tag ->
                case tag of
                    "LT" ->
                        Decode.succeed LT

                    "EQ" ->
                        Decode.succeed EQ

                    "GT" ->
                        Decode.succeed GT

                    _ ->
                        Decode.fail ("Order has no constructor " ++ tag)
            )"""
    , Helper "maybeToJson" [] """maybeToJson : (a -> Value) -> Maybe a -> Value
maybeToJson toItem maybe =
    case maybe of
        Just item ->
            toItem item

        Nothing ->
            Encode.null"""
    , Helper "maybeToArray" [] """maybeToArray : (a -> Value) -> Maybe a -> Value
maybeToArray toItem maybe =
    case maybe of
        Just item ->
            Encode.list toItem [ item ]

        Nothing ->
            Encode.list toItem []"""
    , Helper "maybeFromArray" [] """maybeFromArray : Decoder a -> Decoder (Maybe a)
maybeFromArray fromItem =
    Decode.list fromItem
        |> Decode.andThen
            (\\items ->
                case items of
                    [] ->
                        Decode.succeed Nothing

                    [ item ] ->
                        Decode.succeed (Just item)

                    _ ->
                        Decode.fail "Expected [] or [value]"
            )"""
    , Helper "setToJson" [ "Set" ] """setToJson : (comparable -> Value) -> Set.Set comparable -> Value
setToJson toItem set =
    Encode.list toItem (Set.toList set)"""
    , Helper "setFromJson" [ "Set" ] """setFromJson : Decoder comparable -> Decoder (Set.Set comparable)
setFromJson fromItem =
    Decode.map Set.fromList (Decode.list fromItem)"""
    , Helper "dictToPairs" [ "Dict" ] """dictToPairs : (comparable -> Value) -> (v -> Value) -> Dict.Dict comparable v -> Value
dictToPairs toKey toItem dict =
    Encode.list (\\( key, item ) -> Encode.list identity [ toKey key, toItem item ]) (Dict.toList dict)"""
    , Helper "dictFromPairs" [ "Dict" ] """dictFromPairs : Decoder comparable -> Decoder v -> Decoder (Dict.Dict comparable v)
dictFromPairs fromKey fromItem =
    Decode.map Dict.fromList (Decode.list (tuple2FromJson fromKey fromItem))"""
    , Helper "resultToJson" [] """resultToJson : (e -> Value) -> (a -> Value) -> Result e a -> Value
resultToJson toError toItem result =
    case result of
        Ok item ->
            Encode.list identity [ Encode.string "Ok", toItem item ]

        Err error ->
            Encode.list identity [ Encode.string "Err", toError error ]"""
    , Helper "resultFromJson" [] """resultFromJson : Decoder e -> Decoder a -> Decoder (Result e a)
resultFromJson fromError fromItem =
    Decode.index 0 Decode.string
        |> Decode.andThen
            (\\tag ->
                case tag of
                    "Ok" ->
                        Decode.map Ok (Decode.index 1 fromItem)

                    "Err" ->
                        Decode.map Err (Decode.index 1 fromError)

                    _ ->
                        Decode.fail ("Result has no constructor " ++ tag)
            )"""
    , Helper "unitToJson" [] """unitToJson : () -> Value
unitToJson _ =
    Encode.list identity []"""
    , Helper "tuple2ToJson" [] """tuple2ToJson : (a -> Value) -> (b -> Value) -> ( a, b ) -> Value
tuple2ToJson toFirst toSecond ( first, second ) =
    Encode.list identity [ toFirst first, toSecond second ]"""
    , Helper "tuple2FromJson" [] """tuple2FromJson : Decoder a -> Decoder b -> Decoder ( a, b )
tuple2FromJson fromFirst fromSecond =
    Decode.map2 Tuple.pair (Decode.index 0 fromFirst) (Decode.index 1 fromSecond)"""
    , Helper "tuple3ToJson" [] """tuple3ToJson : (a -> Value) -> (b -> Value) -> (c -> Value) -> ( a, b, c ) -> Value
tuple3ToJson toFirst toSecond toThird ( first, second, third ) =
    Encode.list identity [ toFirst first, toSecond second, toThird third ]"""
    , Helper "tuple3FromJson" [] """tuple3FromJson : Decoder a -> Decoder b -> Decoder c -> Decoder ( a, b, c )
tuple3FromJson fromFirst fromSecond fromThird =
    Decode.map3 (\\first second third -> ( first, second, third )) (Decode.index 0 fromFirst) (Decode.index 1 fromSecond) (Decode.index 2 fromThird)"""
    , Helper "posixToJson" [ "Time" ] """posixToJson : Time.Posix -> Value
posixToJson time =
    Encode.int (Time.posixToMillis time)"""
    , Helper "posixFromJson" [ "Time" ] """posixFromJson : Decoder Time.Posix
posixFromJson =
    Decode.map Time.millisToPosix Decode.int"""
    ]



-- WRITING TYPESCRIPT


writeTypeScript : Dict ( String, String ) Decl -> List String -> (String -> List ( String, Decl )) -> String
writeTypeScript found owners ordered =
    "// Generated by jorn codecs: the JSON that the generated Elm codecs write\n// and read, for TypeScript on the other end. Don't edit it: change the Elm\n// types and run jorn codecs again.\n"
        ++ String.concat
            (List.map
                (\moduleName ->
                    "\nexport declare namespace "
                        ++ moduleName
                        ++ " {\n"
                        ++ String.concat
                            (List.map
                                (\( name, decl ) ->
                                    case decl of
                                        Alias generics body ->
                                            "  export type " ++ name ++ tsGenerics generics ++ " = " ++ tsType found body ++ ";\n"

                                        Custom generics constructors ->
                                            "  export type "
                                                ++ name
                                                ++ tsGenerics generics
                                                ++ " =\n"
                                                ++ String.join "\n"
                                                    (List.map
                                                        (\( constructor, args ) ->
                                                            "    | [" ++ String.join ", " (quote constructor :: List.map (tsType found) args) ++ "]"
                                                        )
                                                        constructors
                                                    )
                                                ++ ";\n"

                                        Manual _ ->
                                            ""
                                )
                                (ordered moduleName)
                            )
                        ++ "}\n"
                )
                owners
            )


tsGenerics : List String -> String
tsGenerics generics =
    if List.isEmpty generics then
        ""

    else
        "<" ++ String.join ", " generics ++ ">"


tsType : Dict ( String, String ) Decl -> Ty -> String
tsType found ty =
    case ty of
        Var name ->
            name

        Tuple items ->
            "[" ++ String.join ", " (List.map (tsType found) items) ++ "]"

        Record [] ->
            "Record<string, never>"

        Record fields ->
            "{ " ++ String.join "; " (List.map (\( field, fieldTy ) -> field ++ ": " ++ tsType found fieldTy) fields) ++ " }"

        Ref key args ->
            case ( key, args ) of
                ( ( "Basics", "Int" ), _ ) ->
                    "number"

                ( ( "Basics", "Float" ), _ ) ->
                    "number"

                ( ( "Basics", "Bool" ), _ ) ->
                    "boolean"

                ( ( "Basics", "Never" ), _ ) ->
                    "never"

                ( ( "Basics", "Order" ), _ ) ->
                    "[\"LT\"] | [\"EQ\"] | [\"GT\"]"

                ( ( "String", "String" ), _ ) ->
                    "string"

                ( ( "Char", "Char" ), _ ) ->
                    "string"

                ( ( "Maybe", "Maybe" ), [ a ] ) ->
                    if nullable found a then
                        "[] | [" ++ tsType found a ++ "]"

                    else
                        tsType found a ++ " | null"

                ( ( "List", "List" ), [ a ] ) ->
                    "Array<" ++ tsType found a ++ ">"

                ( ( "Array", "Array" ), [ a ] ) ->
                    "Array<" ++ tsType found a ++ ">"

                ( ( "Set", "Set" ), [ a ] ) ->
                    "Array<" ++ tsType found a ++ ">"

                ( ( "Dict", "Dict" ), [ k, v ] ) ->
                    if isString found k then
                        "Record<string, " ++ tsType found v ++ ">"

                    else
                        "Array<[" ++ tsType found k ++ ", " ++ tsType found v ++ "]>"

                ( ( "Result", "Result" ), [ e, a ] ) ->
                    "[\"Ok\", " ++ tsType found a ++ "] | [\"Err\", " ++ tsType found e ++ "]"

                ( ( "Json.Encode", "Value" ), _ ) ->
                    "unknown"

                ( ( "Json.Decode", "Value" ), _ ) ->
                    "unknown"

                ( ( "Time", "Posix" ), _ ) ->
                    "number"

                ( ( moduleName, name ), _ ) ->
                    case Dict.get key found of
                        Just (Manual _) ->
                            "unknown"

                        _ ->
                            moduleName ++ "." ++ name ++ tsGenerics (List.map (tsType found) args)
