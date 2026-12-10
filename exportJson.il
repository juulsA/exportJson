;; ===========================================================================
;; exportJson.il  -  Allegro -> InteractiveHtmlBom (iBOM) JSON export
;;
;; Written with Claude (Anthropic AI assistant) as a rewrite of an earlier
;; string-based implementation. The geometry handling (arcs, SVG paths,
;; footprint bounding boxes, pads) follows the original implementation.
;;
;; Requires jsonDecode.il and jsonEncode.il to be loaded first.
;;
;; The export data is built as SKILL tables/lists and written by jsonEncode,
;; so escaping, commas and indentation are handled in one place.
;;
;; Usage (Allegro command line: "exportJson", or SKILL):
;;   exportJson()
;;   exportJson( ?config "ibomConfig.json" )
;;   exportJson( ?exportInnerLayers t ?renderViaHoles t ?rev "B" ?company "ACME" )
;;   exportJsonWriteDefaultConfig( "ibomConfig.json" )   ; config template
;;
;; Output: <working dir>/json/<design>.json, or one file per variant
;;         (<design>_<variant>.json) if a Variants.lst exists.
;;
;; Configuration (see config.json for all options):
;;   silkscreen, fabrication   layer mapping of the drawings
;;   boardOutline              layers of the board outline and cutouts
;;   placeBound                place bound layers (footprint bounding boxes)
;;   settings                  export options, precision, output directory ...
;;   metadata                  revision and company ("" -> asked at export)
;;   bom                       value property, exported properties, pin 1 names
;;
;; Priority of every option:
;;   1. keyword argument of the call    (e.g. ?rev "B", ?excludeDNP nil)
;;   2. config file                     (?config "config.json")
;;   3. built-in default                (identical to the delivered config.json)
;; Revision and company are asked for if they are empty in all three.
;; ===========================================================================

axlCmdRegister( "exportJson" 'exportJson )

; padstack cache, reset for every exported file
ibomPadstackCache = nil

; number format for svg paths, set from the precision setting for every file
ibomFloatFormat = "%.6f"


;; ---------------------------------------------------------------------------
;; Public functions
;; ---------------------------------------------------------------------------

; Keyword arguments default to 'unset, so that an explicitly passed nil
; (e.g. ?excludeDNP nil) can be told apart from "not passed".
procedure( exportJson( @key (exportInnerLayers 'unset) (renderViaHoles 'unset) (excludeDNP 'unset)
                            (pcbLinewidth 'unset) (fabricationLayerLinewidth 'unset) (silkscreenLayerLinewidth 'unset)
                            (margin 'unset) (rev nil) (company nil) (config nil) )
    let( ( defaults defaultSettings layerMapping settings opts visList
           variantInfo variants alternateParts placed (variantCount 0) )

        defaults = ibomDefaultConfig()
        defaultSettings = defaults->settings
        layerMapping = ibomLoadConfig( config defaults )

        ; settings of the config file (nil without config: defaults are used)
        settings = when( config layerMapping->settings )

        ; margin = ( ( left bottom ) ( right top ) )
        when( margin == 'unset
            margin = list(
                list( ibomConfigSetting( settings defaultSettings 'marginLeft )
                      ibomConfigSetting( settings defaultSettings 'marginBottom ) )
                list( ibomConfigSetting( settings defaultSettings 'marginRight )
                      ibomConfigSetting( settings defaultSettings 'marginTop ) )
            )
        )

        ; all options in one place, passed down to the export functions
        ; priority: keyword argument > config file > built-in default
        opts = list( nil
            'exportInnerLayers          ibomOption( exportInnerLayers settings defaultSettings 'exportInnerLayers )
            'renderViaHoles             ibomOption( renderViaHoles settings defaultSettings 'renderViaHoles )
            'excludeDNP                 ibomOption( excludeDNP settings defaultSettings 'excludeDNP )
            'pcbLinewidth               ibomWidthSetting( ibomOption( pcbLinewidth settings defaultSettings
                                                                      'pcbLinewidth ) )
            'fabricationLayerLinewidth  ibomWidthSetting( ibomOption( fabricationLayerLinewidth settings defaultSettings
                                                                      'fabricationLayerLinewidth ) )
            'silkscreenLayerLinewidth   ibomWidthSetting( ibomOption( silkscreenLayerLinewidth settings defaultSettings
                                                                      'silkscreenLayerLinewidth ) )
            'margin                     mapcar( lambda( ( pt ) mapcar( lambda( ( v ) float( v || 0.0 ) ) pt ) ) margin )

            ; revision / company: argument > config > asked at export (nil)
            'rev                        ibomNonEmpty( rev ) || ibomNonEmpty( layerMapping->metadata->revision )
            'company                    ibomNonEmpty( company ) || ibomNonEmpty( layerMapping->metadata->company )
            'layerMapping               layerMapping

            ; settings without keyword argument: config file, else defaults
            'exportCopperTexts  ibomConfigSetting( settings defaultSettings 'exportCopperTexts )
            'exportThieving     ibomConfigSetting( settings defaultSettings 'exportThieving )
            'exportNoNetCopper  ibomConfigSetting( settings defaultSettings 'exportNoNetCopper )
            'precision          ibomPrecisionSetting( ibomConfigSetting( settings defaultSettings 'precision ) )
            'prettyPrint        ibomConfigSetting( settings defaultSettings 'prettyPrint )
            'variantFile        ibomNonEmpty( ibomConfigSetting( settings defaultSettings 'variantFile ) )
            'outputDir          ibomNonEmpty( ibomConfigSetting( settings defaultSettings 'outputDir ) )
            'dummyNetName       ibomNonEmpty( ibomConfigSetting( settings defaultSettings 'dummyNetName ) )

            ; board outline and place bound layers
            'outlineLayers      ibomStringList( layerMapping->boardOutline->layers )
            'cutoutLayers       ibomStringList( layerMapping->boardOutline->cutouts )
            'placeBoundTop      ibomNonEmpty( layerMapping->placeBound->F )
            'placeBoundBottom   ibomNonEmpty( layerMapping->placeBound->B )

            ; bom
            'valueProperty      ibomNonEmpty( layerMapping->bom->valueProperty ) || "VALUE"
            'extraFields        ibomStringList( layerMapping->bom->extraFields )
            'pin1Names          ibomStringList( layerMapping->bom->pin1Names )
        )

        when( opts->excludeDNP
            warn( "Outlines and texts of non-placed components are ignored ...\n" )
        )

        visList = axlVisibleGet()

        ; restore view, selection and find filter even if the export fails
        unwindProtect(
            progn(
                when( opts->variantFile && isFile( opts->variantFile )
                    variantInfo = ibomReadVariants( opts->variantFile )
                    variants = car( variantInfo )
                    alternateParts = cadr( variantInfo )

                    foreach( variant variants
                        printf( "Exporting .json for variant: %s\n" variant )
                        variantCount = variantCount + 1

                        ; placed components of this variant, by refdes
                        placed = makeTable( "placed" nil )
                        foreach( refdes variants[variant]
                            placed[refdes] = t
                        )
                        ibomWriteJsonFile( opts variant placed alternateParts[variant] )
                    )
                )

                when( variantCount == 0
                    warn( "No variants found (%s), exporting entire design ...\n" opts->variantFile || "no variant file" )
                    ibomWriteJsonFile( opts nil nil nil )
                )
            )
            progn(
                axlClearSelSet()
                axlSetFindFilter( ?enabled list( "noall" "alltypes" ) ?onButtons list( "alltypes" ) )
                axlVisibleSet( visList )
            )
        )
        t
    )
)

; write the default configuration as template file
procedure( exportJsonWriteDefaultConfig( file )
    jsonEncode( ibomDefaultConfig() file ?nilAs 'false )
    printf( "Default configuration written to %s\n" file )
    t
)


;; ---------------------------------------------------------------------------
;; Configuration
;; ---------------------------------------------------------------------------

procedure( ibomDefaultConfig()
    ; generated from config.json - keep both in sync
    jsonDecodeString(
        strcat(
            "{"
            "  \"silkscreen\": {"
            "    \"F\": {"
            "      \"layers\": ["
            "        \"BOARD GEOMETRY/SILKSCREEN_TOP\","
            "        \"PACKAGE GEOMETRY/SILKSCREEN_TOP\","
            "        \"REF DES/SILKSCREEN_TOP\","
            "        \"COMPONENT VALUE/SILKSCREEN_TOP\""
            "      ],"
            "      \"refdes\": \"REF DES/SILKSCREEN_TOP\","
            "      \"value\": \"COMPONENT VALUE/SILKSCREEN_TOP\""
            "    },"
            "    \"B\": {"
            "      \"layers\": ["
            "        \"BOARD GEOMETRY/SILKSCREEN_BOTTOM\","
            "        \"PACKAGE GEOMETRY/SILKSCREEN_BOTTOM\","
            "        \"REF DES/SILKSCREEN_BOTTOM\","
            "        \"COMPONENT VALUE/SILKSCREEN_BOTTOM\""
            "      ],"
            "      \"refdes\": \"REF DES/SILKSCREEN_BOTTOM\","
            "      \"value\": \"COMPONENT VALUE/SILKSCREEN_BOTTOM\""
            "    }"
            "  },"
            "  \"fabrication\": {"
            "    \"F\": {"
            "      \"layers\": ["
            "        \"BOARD GEOMETRY/ASSEMBLY_TOP\","
            "        \"PACKAGE GEOMETRY/ASSEMBLY_TOP\","
            "        \"REF DES/ASSEMBLY_TOP\","
            "        \"COMPONENT VALUE/ASSEMBLY_TOP\""
            "      ],"
            "      \"refdes\": \"REF DES/ASSEMBLY_TOP\","
            "      \"value\": \"COMPONENT VALUE/ASSEMBLY_TOP\""
            "    },"
            "    \"B\": {"
            "      \"layers\": ["
            "        \"BOARD GEOMETRY/ASSEMBLY_BOTTOM\","
            "        \"PACKAGE GEOMETRY/ASSEMBLY_BOTTOM\","
            "        \"REF DES/ASSEMBLY_BOTTOM\","
            "        \"COMPONENT VALUE/ASSEMBLY_BOTTOM\""
            "      ],"
            "      \"refdes\": \"REF DES/ASSEMBLY_BOTTOM\","
            "      \"value\": \"COMPONENT VALUE/ASSEMBLY_BOTTOM\""
            "    }"
            "  },"
            "  \"boardOutline\": {"
            "    \"layers\": ["
            "      \"BOARD GEOMETRY/OUTLINE\""
            "    ],"
            "    \"cutouts\": ["
            "      \"BOARD GEOMETRY/CUTOUT\""
            "    ]"
            "  },"
            "  \"placeBound\": {"
            "    \"F\": \"PACKAGE GEOMETRY/PLACE_BOUND_TOP\","
            "    \"B\": \"PACKAGE GEOMETRY/PLACE_BOUND_BOTTOM\""
            "  },"
            "  \"settings\": {"
            "    \"exportInnerLayers\": false,"
            "    \"renderViaHoles\": true,"
            "    \"excludeDNP\": false,"
            "    \"exportCopperTexts\": true,"
            "    \"exportThieving\": true,"
            "    \"exportNoNetCopper\": true,"
            "    \"pcbLinewidth\": \"design\","
            "    \"fabricationLayerLinewidth\": \"design\","
            "    \"silkscreenLayerLinewidth\": \"design\","
            "    \"marginTop\": 0.0,"
            "    \"marginRight\": 0.0,"
            "    \"marginBottom\": 0.0,"
            "    \"marginLeft\": 0.0,"
            "    \"precision\": 6,"
            "    \"prettyPrint\": true,"
            "    \"variantFile\": \"Variants.lst\","
            "    \"outputDir\": \"json\","
            "    \"dummyNetName\": \"Dummy\""
            "  },"
            "  \"metadata\": {"
            "    \"revision\": \"\","
            "    \"company\": \"\""
            "  },"
            "  \"bom\": {"
            "    \"valueProperty\": \"VALUE\","
            "    \"extraFields\": [],"
            "    \"pin1Names\": ["
            "      \"1\","
            "      \"A\","
            "      \"A1\""
            "    ]"
            "  }"
            "}"
        )
        ?falseValue 'false
        ?nullValue 'null
    )
)

procedure( ibomLoadConfig( file defaults )
    let( ( config )
        if( file then
            unless( isFile( file )
                error( "exportJson: config file '%s' not found\n" file )
            )
            config = jsonDecode( file ?falseValue 'false ?nullValue 'null )
            unless( tablep( config )
                error( "exportJson: config file '%s' must contain a JSON object\n" file )
            )
            ; missing sections and keys are taken from the defaults
            ; (settings are not merged: missing settings use the keyword arguments)
            foreach( section '(silkscreen fabrication boardOutline placeBound metadata bom)
                config[section] = ibomMergeSection( config[section] defaults[section] )
            )
            config
        else
            defaults
        )
    )
)

; fill missing keys of a config section from the default section
procedure( ibomMergeSection( section default )
    if( tablep( section ) then
        foreach( key default
            unless( section[key]
                section[key] = default[key]
            )
        )
        section
    else
        default
    )
)

; setting from the config file, else from the default config
procedure( ibomConfigSetting( settings defaultSettings key )
    ibomSetting( settings key ibomSetting( defaultSettings key nil ) )
)

; keyword argument if passed, else config file, else default config
procedure( ibomOption( argument settings defaultSettings key )
    if( argument == 'unset then
        ibomConfigSetting( settings defaultSettings key )
    else
        argument
    )
)

; read a setting; 'false -> nil, missing/null -> default
procedure( ibomSetting( settings key default )
    let( ( (value settings && settings[key]) )
        cond(
            ( value == 'false                  nil )
            ( null( value ) || value == 'null  default )
            ( t                                value )
        )
    )
)

; line width setting: nil/"design" -> nil (use design values), number -> float
procedure( ibomWidthSetting( value )
    cond(
        ( null( value ) || value == "design"  nil )
        ( numberp( value )                    float( value ) )
        ( t error( "exportJson: invalid line width %L (number or \"design\" expected)\n" value ) )
    )
)

; number of decimal places: integer 0 ... 12
procedure( ibomPrecisionSetting( value )
    cond(
        ( null( value )                                   6 )
        ( fixp( value ) && value >= 0 && value <= 12      value )
        ( t error( "exportJson: invalid precision %L (integer 0 ... 12 expected)\n" value ) )
    )
)

; string or list of strings -> list of strings
procedure( ibomStringList( value )
    cond(
        ( null( value )    nil )
        ( stringp( value ) list( value ) )
        ( listp( value )   setof( item value stringp( item ) && item != "" ) )
        ( t error( "exportJson: list of layer/property names expected, got %L\n" value ) )
    )
)

; non-empty string or nil
procedure( ibomNonEmpty( value )
    when( stringp( value ) && value != ""
        value
    )
)

; output directory: absolute path, or relative to the working directory
procedure( ibomOutputDir( dir )
    unless( dir
        dir = "json"
    )
    if( pcreMatchp( "^(/|\\\\|[A-Za-z]:)" dir ) then
        dir
    else
        strcat( getWorkingDir() "/" dir )
    )
)


;; ---------------------------------------------------------------------------
;; Variants
;; ---------------------------------------------------------------------------

; Variants.lst -> list( variants alternateParts )
;   variants:       table variant -> list of placed refdes
;   alternateParts: table variant -> table refdes -> table property -> value
;
; Alternate part entries may span several lines, e.g.
;   (R5 PART_NUMBER="12345" VALUE="10k"
;    TOLERANCE="1%" )
; They are collected until the closing bracket and parsed afterwards.
procedure( ibomReadVariants( file )
    let( ( (state "findVariant") pattern trimPattern leadingPattern lineEndPattern port line trimmed
           subStrings currentVariant variants alternateParts parts symbols placed (partText nil) part )
        pattern = pcreCompile( "[(\")]" )
        trimPattern = pcreCompile( "^\\s+|\\s+$" )
        leadingPattern = pcreCompile( "^\\s+" )
        lineEndPattern = pcreCompile( "[\\r\\n]+$" )

        port = infile( file )
        unless( port
            error( "exportJson: cannot read variant file '%s'\n" file )
        )

        variants = makeTable( "variants" nil )
        alternateParts = makeTable( "alternateParts" nil )
        parts = makeTable( "parts" nil )

        unwindProtect(
            while( gets( line port )
                ; trimmed line: independent of tabs/spaces and CRLF line endings
                trimmed = pcreReplace( trimPattern line "" 0 )

                case( state
                    ( "findVariant"
                        subStrings = parseString( line "\"" )
                        when( length( subStrings ) == 3
                            currentVariant = cadr( subStrings )
                            state = "awaitStartCondition"
                        )
                    )
                    ( "awaitStartCondition"
                        when( trimmed == "(base"
                            symbols = nil
                            state = "appendSymbols"
                        )
                    )
                    ( "appendSymbols"
                        if( trimmed == ")" then
                            state = "awaitEndCondition"
                        else
                            symbols = append( symbols parseString( trimmed " \t" ) )
                        )
                    )
                    ( "awaitEndCondition"
                        cond(
                            ; continuation line of an alternate part entry
                            ( partText
                                partText = strcat( partText
                                                   pcreReplace( lineEndPattern
                                                                pcreReplace( leadingPattern line "" 0 ) "" 0 ) )
                            )
                            ; end of the variant
                            ( trimmed == ")"
                                ; clean refdes, drop duplicates (alternate parts may also be in the base list)
                                placed = nil
                                foreach( symbol remove( ")" symbols )
                                    symbol = pcreReplace( pattern symbol "" 0 )
                                    unless( member( symbol placed )
                                        placed = cons( symbol placed )
                                    )
                                )
                                variants[currentVariant] = reverse( placed )
                                alternateParts[currentVariant] = parts
                                parts = makeTable( "parts" nil )
                                state = "findVariant"
                            )
                            ; start of an alternate part entry: (REFDES KEY="value" ...)
                            ( pcreMatchp( "^\\(" trimmed )
                                partText = pcreReplace( lineEndPattern pcreReplace( leadingPattern line "" 0 ) "" 0 )
                            )
                        )

                        ; parse the entry as soon as its bracket is closed
                        when( partText && ibomVariantPartComplete( partText )
                            part = ibomParseVariantPart( partText )
                            when( car( part )
                                parts[car( part )] = cadr( part )
                                symbols = append( symbols list( car( part ) ) )
                            )
                            partText = nil
                        )
                    )
                )
            )
            close( port )
        )
        list( variants alternateParts )
    )
)

; t if all brackets outside of quoted values are closed
procedure( ibomVariantPartComplete( text )
    let( ( (depth 0) (inQuote nil) ch )
        for( i 1 strlen( text )
            ch = substring( text i 1 )
            cond(
                ( ch == "\""           inQuote = !inQuote )
                ( inQuote              nil )
                ( ch == "("            depth = depth + 1 )
                ( ch == ")"            depth = depth - 1 )
            )
        )
        !inQuote && depth <= 0
    )
)

; "(REFDES KEY="value" KEY2="value with spaces" )" -> list( refDes propertiesTable )
; quoted values are taken as they are, unquoted values up to the next blank
procedure( ibomParseVariantPart( text )
    let( ( (inQuote nil) (token "") (key nil) (value "") (refDes nil) properties ch )
        properties = makeTable( "properties" nil )

        ; a trailing blank flushes the last token
        text = strcat( text " " )

        for( i 1 strlen( text )
            ch = substring( text i 1 )
            cond(
                ; inside a quoted value
                ( inQuote
                    if( ch == "\"" then
                        when( key
                            properties[key] = value
                        )
                        key = nil
                        inQuote = nil
                    else
                        value = strcat( value ch )
                    )
                )
                ; start of a quoted value
                ( ch == "\""
                    inQuote = t
                    value = ""
                )
                ; end of a key
                ( ch == "="
                    key = token
                    token = ""
                )
                ; separators: end of refdes or of an unquoted value
                ( member( ch '( " " "\t" "(" ")" ) )
                    when( token != ""
                        if( key then
                            properties[key] = token
                            key = nil
                        else
                            unless( refDes
                                refDes = token
                            )
                        )
                        token = ""
                    )
                )
                ( t
                    token = strcat( token ch )
                )
            )
        )
        list( refDes properties )
    )
)


;; ---------------------------------------------------------------------------
;; File output
;; ---------------------------------------------------------------------------

procedure( ibomWriteJsonFile( opts variant placed alternateParts )
    let( ( dsnName fileName jsonDir outFile data )
        dsnName = axlCurrentDesign()
        fileName = dsnName

        when( variant
            dsnName = strcat( dsnName " - " variant )
            fileName = lowerCase( strcat( fileName "_" variant ) )
        )

        ; replace characters that are not allowed in file names
        fileName = pcreReplace( pcreCompile( "[\\\\/:*?\"<>|]" ) fileName "_" 0 )

        jsonDir = ibomOutputDir( opts->outputDir )
        unless( isDir( jsonDir )
            createDir( jsonDir )
        )

        if( isDir( jsonDir ) then
            outFile = strcat( jsonDir "/" fileName ".json" )
            ibomPadstackCache = makeTable( "padstacks" nil )
            ibomFloatFormat = sprintf( nil "%%.%df" opts->precision )

            data = jsonObject(
                "spec_version" 1
                "pcbdata"      ibomPcbData( opts dsnName placed )
                "components"   ibomComponents( placed alternateParts opts )
            )

            ; nil is written as [] (empty pads, drawings, attr, ...)
            jsonEncode( data outFile ?nilAs 'array ?indent "\t"
                        ?pretty opts->prettyPrint ?floatFormat ibomFloatFormat )
            printf( "Export complete: %s\n" outFile )
            outFile
        else
            axlUIConfirm( sprintf( nil "Directory '%s' could not be created." jsonDir ) 'error )
            nil
        )
    )
)

procedure( ibomPcbData( opts dsnName placed )
    let( ( metadata board symbolData copper )
        metadata   = ibomMetadata( opts dsnName )
        board      = ibomBoardGeometry( opts )
        symbolData = ibomSymbols( opts placed )
        copper     = ibomCopper( opts )

        jsonObject(
            "metadata"   metadata
            "edges_bbox" car( board )
            "edges"      cadr( board )
            "drawings"   car( symbolData )
            "footprints" cadr( symbolData )
            "tracks"     car( copper )
            "zones"      cadr( copper )
            "nets"       ibomNets()
        )
    )
)


;; ---------------------------------------------------------------------------
;; Metadata, nets, components
;; ---------------------------------------------------------------------------

procedure( ibomMetadata( opts dsnName )
    let( ( rev tm )
        ; revision is asked for every file (may differ per variant)
        rev = opts->rev
        when( null( rev ) || rev == ""
            rev = axlUIPrompt( strcat( "Enter revision for " dsnName ":" ) ) || ""
        )

        ; company is asked only once
        when( null( opts->company ) || opts->company == ""
            opts->company = axlUIPrompt( "Enter company name:" ) || ""
        )

        tm = timeToTm( stringToTime( getCurrentTime() ) )

        jsonObject(
            "title"    upperCase( dsnName )
            "revision" rev
            "company"  opts->company
            "date"     sprintf( nil "%d.%d.%02d" tm->tm_mday tm->tm_mon + 1 mod( tm->tm_year 100 ) )
        )
    )
)

procedure( ibomNets()
    let( ( (names nil) )
        foreach( net axlDBGetDesign()->nets
            when( stringp( net->name )
                names = tconc( names net->name )
            )
        )
        car( names )
    )
)

procedure( ibomComponents( placed alternateParts opts )
    let( ( (components nil) refdes props alternate value fields name )
        foreach( symbol axlDBGetDesign()->symbols
            refdes = symbol->refdes
            when( refdes
                props = when( symbol->component && symbol->component->compdef
                    axlDBGetProperties( symbol->component->compdef )
                )

                ; value: alternate part of the variant, else value property
                alternate = alternateParts && alternateParts[refdes]
                value = ( alternate && ( alternate[opts->valueProperty] || alternate["VALUE"] ) )
                        || ibomFindProperty( props opts->valueProperty )
                value = if( value then ibomPropertyString( value ) else "undefined" )

                fields = makeTable( "extraFields" nil )
                when( placed && !placed[refdes]
                    fields["DNP"] = "1"
                )
                ; all properties, or only those listed in bom.extraFields
                foreach( prop props
                    name = ibomPropertyName( car( prop ) )
                    when( null( opts->extraFields ) || ibomMemberIgnoreCase( name opts->extraFields )
                        fields[name] = ibomPropertyString( cadr( prop ) )
                    )
                )

                components = tconc( components
                    jsonObject(
                        "attr"         ""
                        "footprint"    symbol->component->package || ""
                        "layer"        if( symbol->isMirrored then "B" else "F" )
                        "ref"          refdes
                        "val"          value
                        "extra_fields" fields
                    )
                )
            )
        )
        car( components )
    )
)

; value of a property by name (case insensitive)
procedure( ibomFindProperty( props name )
    let( ( value )
        foreach( prop props
            when( !value && upperCase( ibomPropertyName( car( prop ) ) ) == upperCase( name )
                value = cadr( prop )
            )
        )
        value
    )
)

procedure( ibomMemberIgnoreCase( name names )
    exists( item names upperCase( item ) == upperCase( name ) )
)

procedure( ibomPropertyName( name )
    if( symbolp( name ) then get_pname( name ) else sprintf( nil "%L" name ) )
)

procedure( ibomPropertyString( value )
    cond(
        ( stringp( value ) value )
        ( fixp( value )    sprintf( nil "%d" value ) )
        ( floatp( value )  jsonEncodeFloat( value ) )
        ( t                sprintf( nil "%L" value ) )
    )
)


;; ---------------------------------------------------------------------------
;; Board geometry
;; ---------------------------------------------------------------------------

; -> list( edges_bbox edges )
procedure( ibomBoardGeometry( opts )
    let( ( segments extents margin minX minY maxX maxY (edges nil) )
        ; newer designs: design outline
        segments = copy( axlDBGetDesign()->designOutline->segments )

        ; lines/shapes on the outline layers (boardOutline.layers)
        foreach( layer opts->outlineLayers
            foreach( obj ibomSelectOnLayer( layer '("lines" "shapes") )
                segments = append( segments obj->segments )
            )
        )

        unless( segments
            error( "exportJson: no board geometry found\n" )
        )

        ; board edges
        foreach( segment segments
            edges = ibomAdd( edges ibomDrawingSegment( segment opts->pcbLinewidth || segment->width ) )
        )

        ; cutouts (boardOutline.cutouts)
        foreach( layer opts->cutoutLayers
            foreach( cutout axlDBGetShapes( layer )
                foreach( segment cutout->segments
                    edges = ibomAdd( edges ibomDrawingSegment( segment opts->pcbLinewidth || segment->width ) )
                )
            )
        )

        ; bounding box; margin = ( ( left bottom ) ( right top ) )
        ; iBOM y axis is inverted: Allegro top edge -> iBOM min y
        extents = axlDBGetExtents( segments nil )
        margin = opts->margin
        minX = caar( extents ) - caar( margin )
        maxX = caadr( extents ) + caadr( margin )
        minY = -cadadr( extents ) - cadadr( margin )
        maxY = -cadar( extents ) + cadar( margin )

        list(
            jsonObject( "minx" minX "miny" minY "maxx" maxX "maxy" maxY )
            car( edges )
        )
    )
)


;; ---------------------------------------------------------------------------
;; Symbols: drawings (silkscreen/fabrication) and footprints
;; ---------------------------------------------------------------------------

; -> list( drawings footprints )
procedure( ibomSymbols( opts placed )
    let( ( mapping targets (footprints nil) exclude )
        mapping = opts->layerMapping

        ; one target per drawing layer group
        targets = list(
            list( nil 'map mapping->silkscreen->F  'linewidth opts->silkscreenLayerLinewidth  'items nil )
            list( nil 'map mapping->silkscreen->B  'linewidth opts->silkscreenLayerLinewidth  'items nil )
            list( nil 'map mapping->fabrication->F 'linewidth opts->fabricationLayerLinewidth 'items nil )
            list( nil 'map mapping->fabrication->B 'linewidth opts->fabricationLayerLinewidth 'items nil )
        )

        ; symbol graphics
        foreach( symbol axlDBGetDesign()->symbols
            when( symbol->refdes
                footprints = ibomAdd( footprints ibomFootprint( symbol opts ) )

                ; non-placed components can be excluded from the drawings
                exclude = opts->excludeDNP && placed && !placed[symbol->refdes]

                unless( exclude
                    foreach( child symbol->children
                        foreach( target targets
                            when( member( child->layer target->map->layers )
                                foreach( element ibomDrawingElements( child opts target->linewidth
                                                                      target->map->refdes target->map->value )
                                    target->items = tconc( target->items element )
                                )
                            )
                        )
                    )
                )
            )
        )

        ; board level graphics (not part of a symbol with refdes)
        foreach( target targets
            foreach( layer target->map->layers
                foreach( obj ibomSelectOnLayer( layer '("lines" "shapes" "text") )
                    unless( obj->parent->refdes
                        foreach( element ibomDrawingElements( obj opts target->linewidth nil nil )
                            target->items = tconc( target->items element )
                        )
                    )
                )
            )
        )

        list(
            jsonObject(
                "silkscreen"  jsonObject( "F" car( nth( 0 targets )->items )
                                          "B" car( nth( 1 targets )->items ) )
                "fabrication" jsonObject( "F" car( nth( 2 targets )->items )
                                          "B" car( nth( 3 targets )->items ) )
            )
            car( footprints )
        )
    )
)

; db object (path, shape, polygon, text) -> list of drawing elements
procedure( ibomDrawingElements( obj opts linewidth refdesLayer valueLayer )
    let( ( (elements nil) textType )
        case( obj->objType
            ( "path"
                foreach( segment obj->segments
                    elements = ibomAdd( elements ibomDrawingSegment( segment linewidth || segment->width ) )
                )
            )
            ( ( "shape" "polygon" )
                elements = ibomAdd( elements ibomPolygon( obj ) )
            )
            ( "text"
                textType = cond(
                    ( refdesLayer && obj->layer == refdesLayer  "refdes" )
                    ( valueLayer && obj->layer == valueLayer    "value" )
                    ( t nil )
                )
                elements = ibomAdd( elements ibomTextElement( obj textType ) )
            )
        )
        car( elements )
    )
)

procedure( ibomFootprint( symbol opts )
    let( ( xy angle sizeCenterTop sizeCenterBottom sizeCenter extents
           xSize ySize center xCenter yCenter corner (pads nil) )
        xy = symbol->xy
        angle = float( symbol->rotation )

        ; placement boundaries (placeBound.F / placeBound.B)
        foreach( child symbol->children
            when( child->objType == "shape"
                cond(
                    ( opts->placeBoundTop && child->layer == opts->placeBoundTop
                        sizeCenterTop = ibomBoundarySizeCenter( child->segments, xCoord( xy ), -yCoord( xy ), angle )
                    )
                    ( opts->placeBoundBottom && child->layer == opts->placeBoundBottom
                        sizeCenterBottom = ibomBoundarySizeCenter( child->segments, xCoord( xy ), -yCoord( xy ), angle )
                    )
                )
            )
        )

        ; if boundaries are defined on both layers, combine them
        sizeCenter = cond(
            ( sizeCenterTop && sizeCenterBottom  ibomMergeBoundaries( sizeCenterTop sizeCenterBottom ) )
            ( sizeCenterTop                      sizeCenterTop )
            ( t                                  sizeCenterBottom )
        )

        if( sizeCenter then
            xSize = xCoord( car( sizeCenter ) )
            ySize = yCoord( car( sizeCenter ) )
            center = ibomRotateVector( cadr( sizeCenter ), -angle )
            xCenter = xCoord( center )
            yCenter = yCoord( center )
        else
            ; no boundary: extents of the symbol, centered on its origin
            extents = axlDBGetExtents( symbol nil )
            xSize = caadr( extents ) - caar( extents )
            ySize = cadadr( extents ) - cadar( extents )
            xCenter = 0.0
            yCenter = 0.0
        )

        ; corner of the bounding box relative to the symbol origin
        corner = ibomRotateVector( list( -xSize / 2.0, -ySize / 2.0 ), -angle )

        foreach( pin symbol->pins
            foreach( pad ibomPads( pin opts )
                pads = tconc( pads pad )
            )
        )

        jsonObject(
            "ref"      symbol->refdes
            "center"   ibomPoint( xy )
            "bbox"     jsonObject(
                           "pos"    list( xCoord( xy ) + xCoord( corner ) + xCenter,
                                          -yCoord( xy ) + yCoord( corner ) + yCenter )
                           "angle"  angle
                           "relpos" list( 0.0 0.0 )
                           "size"   list( float( xSize ) float( ySize ) )
                       )
            "pads"     car( pads )
            "drawings" nil
            "layer"    if( symbol->isMirrored then "B" else "F" )
        )
    )
)

; size and center of a boundary, relative to the symbol origin and unrotated
; -> list( list( xSize ySize ) list( xCenter yCenter ) )
procedure( ibomBoundarySizeCenter( segments xOffset yOffset rotation )
    let( ( (xs nil) (ys nil) points xy xMin xMax yMin yMax )
        foreach( segment segments
            points = if( segment->radius then segment->bBox else segment->startEnd )
            foreach( point points
                ; y axis is inverted, rotating by the symbol rotation undoes it
                xy = ibomRotateVector( list( car( point ) - xOffset, -cadr( point ) - yOffset ), rotation )
                xs = cons( car( xy ) xs )
                ys = cons( cadr( xy ) ys )
            )
        )
        when( xs
            xMin = apply( 'min xs )
            xMax = apply( 'max xs )
            yMin = apply( 'min ys )
            yMax = apply( 'max ys )
            list(
                list( xMax - xMin, yMax - yMin )
                list( ( xMin + xMax ) / 2.0, ( yMin + yMax ) / 2.0 )
            )
        )
    )
)

; union of two boundaries (size/center pairs)
procedure( ibomMergeBoundaries( a b )
    let( ( left right bottom top )
        left   = min( ibomBoxEdge( a, 0, -1 ), ibomBoxEdge( b, 0, -1 ) )
        right  = max( ibomBoxEdge( a, 0, 1 ),  ibomBoxEdge( b, 0, 1 ) )
        bottom = min( ibomBoxEdge( a, 1, -1 ), ibomBoxEdge( b, 1, -1 ) )
        top    = max( ibomBoxEdge( a, 1, 1 ),  ibomBoxEdge( b, 1, 1 ) )
        list(
            list( right - left, top - bottom )
            list( ( left + right ) / 2.0, ( bottom + top ) / 2.0 )
        )
    )
)

; edge of a size/center box: axis 0 = x, 1 = y; direction -1 = min, 1 = max
procedure( ibomBoxEdge( sizeCenter axis direction )
    nth( axis cadr( sizeCenter ) ) + direction * nth( axis car( sizeCenter ) ) / 2.0
)


;; ---------------------------------------------------------------------------
;; Pads
;; ---------------------------------------------------------------------------

ibomCustomPadShapes = '( "OCTAGON" "SQUARE" "RECTANGLE" "OBLONG_X" "OBLONG_Y" "SHAPE"
                         "ROUNDED_RECTANGLE" "CHAMFERED_RECTANGLE" "N_SIDED_POLY" )

; pin -> list of pads (one per outer layer)
procedure( ibomPads( pin opts )
    let( ( pos net angle isPinOne padstack padLayers (pads nil) (first t)
           drill dbLayer pad bBox size shape svgpath element )
        pos = ibomPoint( pin->xy )
        net = ibomNetName( pin )
        angle = float( pin->rotation )
        isPinOne = member( pin->number opts->pin1Names )
        padstack = ibomPadstack( pin->name )

        ; outer layers of the padstack; mechanical holes get a zero size pad on top
        padLayers = setof( layer '("ETCH/TOP" "ETCH/BOTTOM") member( layer padstack->startEnd ) )
        unless( padLayers
            padLayers = list( "ETCH/TOP" )
        )

        foreach( padLayer padLayers
            ; the drill is only attached to the first pad of a through-hole pin
            drill = when( first && pin->isThrough
                ibomDrill( padstack )
            )

            ; mirrored symbols swap top and bottom
            dbLayer = if( pin->isMirrored then ibomOppositeLayer( padLayer ) else padLayer )

            pad = axlDBGetPad( pin dbLayer "REGULAR" )
            bBox = pad && pad->bBox
            shape = "circle"
            svgpath = nil
            size = if( bBox then
                list( caadr( bBox ) - caar( bBox ), cadadr( bBox ) - cadar( bBox ) )
            else
                list( 0.0 0.0 )
            )

            when( bBox
                case( pad->figureName
                    ( "CIRCLE"
                        shape = "circle"
                    )
                    ( "NULL"
                        ; mechanical pin
                        size = list( 0.0 0.0 )
                    )
                    ( "DONUT"
                        when( pad->inside
                            shape = "custom"
                            svgpath = ibomDonutSvg( pad->inside xCoord( size ) )
                        )
                    )
                    ( t
                        unless( member( pad->figureName ibomCustomPadShapes )
                            warn( "exportJson: pad shape %s of %s.%s exported as outline\n"
                                  pad->figureName pin->parent->refdes pin->number )
                        )
                        if( pad->figure then
                            shape = "custom"
                            svgpath = ibomSvgFromFigure( pad->figure xCoord( pos ) yCoord( pos ) angle )
                        else
                            shape = "rect"
                        )
                    )
                )
            )

            element = jsonObject(
                "layers" list( if( dbLayer == "ETCH/TOP" then "F" else "B" ) )
                "pos"    pos
                "size"   size
                "angle"  angle
                "shape"  shape
                "net"    net
                "type"   if( drill then "th" else "smd" )
            )
            when( svgpath
                nconc( element list( "svgpath" svgpath ) )
            )
            when( isPinOne
                nconc( element list( "pin1" 1 ) )
            )
            when( drill
                nconc( element drill )
            )

            pads = tconc( pads element )
            first = nil
        )
        car( pads )
    )
)

; drill information as key/value list for a pad object
procedure( ibomDrill( padstack )
    let( ( offset )
        offset = padstack->drillOffset || list( 0.0 0.0 )
        append(
            if( padstack->usage == "Slot" then
                list( "drillshape" "oblong"
                      "drillsize"  list( float( padstack->drillSizeWidth ) float( padstack->drillSizeHeight ) ) )
            else
                list( "drillshape" "circle"
                      "drillsize"  list( float( padstack->drillDiameter ) 0.0 ) )
            )
            list( "offset" list( float( car( offset ) ) float( cadr( offset ) ) ) )
        )
    )
)

procedure( ibomDonutSvg( innerDiameter outerDiameter )
    let( ( (outer outerDiameter / 2.0) (inner innerDiameter / 2.0) )
        strcat(
            ibomSvgArc( t list( 0.0 0.0 ) list( list( outer 0.0 ) list( outer 0.0 ) ) t outer t )
            " "
            ibomSvgArc( t list( 0.0 0.0 ) list( list( inner 0.0 ) list( inner 0.0 ) ) nil inner t )
        )
    )
)

procedure( ibomPadstack( name )
    unless( ibomPadstackCache
        ibomPadstackCache = makeTable( "padstacks" nil )
    )
    unless( ibomPadstackCache[name]
        ibomPadstackCache[name] = axlLoadPadstack( name )
    )
    ibomPadstackCache[name]
)

procedure( ibomOppositeLayer( layer )
    if( layer == "ETCH/TOP" then "ETCH/BOTTOM" else "ETCH/TOP" )
)


;; ---------------------------------------------------------------------------
;; Copper: tracks, vias, zones
;; ---------------------------------------------------------------------------

; -> list( tracks zones )
procedure( ibomCopper( opts )
    let( ( layers tracks zones nets dummy (trackPairs nil) (zonePairs nil) )
        layers = setof( layer mapcar( lambda( ( name ) strcat( "ETCH/" name ) ) axlSubclassRoute() )
                        ibomLayerExported( layer opts ) )

        ; layer -> tconc list of elements
        tracks = makeTable( "tracks" nil )
        zones = makeTable( "zones" nil )

        nets = axlDBGetDesign()->nets

        ; dummy nets are drawn too (settings.dummyNetName, "" = none)
        when( opts->dummyNetName
            axlClearSelSet()
            dummy = axlSelectByName( "NET" opts->dummyNetName )
            axlClearSelSet()
            when( dummy && listp( dummy )
                nets = append( nets dummy )
            )
        )

        foreach( net nets
            foreach( branch net->branches
                foreach( child branch->children
                    case( child->objType
                        ( "path"
                            when( member( child->layer layers )
                                foreach( segment child->segments
                                    ibomTableAdd( tracks child->layer ibomTrackSegment( segment nil ) )
                                )
                            )
                        )
                        ( "shape"
                            when( member( child->layer layers )
                                ibomTableAdd( zones child->layer ibomZone( child ) )
                            )
                        )
                        ( "via"
                            foreach( layer layers
                                ibomTableAdd( tracks layer ibomVia( child layer opts->renderViaHoles ) )
                            )
                        )
                        ( ( "pin" "tee" )
                            ; nothing to draw
                            nil
                        )
                        ( t
                            printf( "exportJson: %s was not considered\n" child->objType )
                        )
                    )
                )
            )
        )

        foreach( layer layers
            when( opts->exportCopperTexts
                ibomCopperTexts( layer tracks zones )
            )
            when( opts->exportThieving
                ibomThieving( layer zones )
            )
            when( opts->exportNoNetCopper
                ibomNoNetCopper( layer tracks )
            )

            trackPairs = append( trackPairs list( ibomLayerName( layer ) car( tracks[layer] ) ) )
            zonePairs = append( zonePairs list( ibomLayerName( layer ) car( zones[layer] ) ) )
        )

        list(
            apply( 'jsonObject trackPairs )
            apply( 'jsonObject zonePairs )
        )
    )
)

procedure( ibomLayerExported( layer opts )
    opts->exportInnerLayers || layer == "ETCH/TOP" || layer == "ETCH/BOTTOM"
)

procedure( ibomLayerName( layer )
    case( layer
        ( "ETCH/TOP"    "F" )
        ( "ETCH/BOTTOM" "B" )
        ( t             layer )
    )
)

; via on one layer; nil if the via has no pad there (blind/buried vias)
procedure( ibomVia( via layer renderViaHole )
    let( ( pad bBox pos element )
        pad = axlDBGetPad( via layer "REGULAR" )
        bBox = pad && pad->bBox
        when( bBox && pad->figureName != "NULL"
            pos = ibomPoint( via->xy )
            element = jsonObject(
                "start" pos
                "end"   pos
                "width" float( abs( caadr( bBox ) - caar( bBox ) ) )
                "net"   ibomNetName( via )
            )
            when( renderViaHole
                nconc( element list( "drillsize" float( ibomPadstack( via->name )->drillDiameter ) ) )
            )
            element
        )
    )
)

procedure( ibomZone( shape )
    jsonObject(
        "svgpath"  ibomShapeSvg( shape )
        "fillrule" "evenodd"
        "net"      ibomNetName( shape )
    )
)

; texts on copper layers
procedure( ibomCopperTexts( layer tracks zones )
    let( ( width previous point textBlock )
        foreach( text axlDBGetDesign()->text
            when( text->layer == layer
                textBlock = text->textBlock && axlGetParam( strcat( "paramTextBlock:" text->textBlock ) )
                if( textBlock then
                    ; stroke text: one track per line segment
                    width = float( textBlock->photoWidth )
                    foreach( pathList axlText2Lines( text )
                        foreach( path pathList
                            previous = nil
                            foreach( segment axlPathGetPathSegs( path )
                                point = ibomPoint( segment->_endPoint )
                                when( previous
                                    ibomTableAdd( tracks layer
                                        jsonObject( "start" previous "end" point "width" width "net" "" ) )
                                )
                                previous = point
                            )
                        )
                    )
                else
                    ; true type text has no stroke width: export as filled zone
                    ibomTableAdd( zones layer
                        jsonObject( "svgpath" ibomTextSvgPath( text ) "fillrule" "evenodd" "net" "" ) )
                )
            )
        )
    )
)

; copper thieving, rendered as zones
procedure( ibomThieving( layer zones )
    foreach( group axlDBGetDesign()->groups
        when( group->type == "THIEVING_GROUP"
            foreach( groupMember group->groupMembers
                foreach( pad groupMember->pads
                    when( pad->figure && pad->layer == layer
                        ibomTableAdd( zones layer
                            jsonObject(
                                "svgpath"  ibomSvgFromFigure( pad->figure 0.0 0.0 0.0 )
                                "fillrule" "evenodd"
                                "net"      ""
                            )
                        )
                    )
                )
            )
        )
    )
)

; lines on copper layers without net
procedure( ibomNoNetCopper( layer tracks )
    foreach( obj ibomSelectOnLayer( layer '("lines") )
        when( obj->layer == layer
            foreach( segment obj->segments
                ibomTableAdd( tracks layer ibomTrackSegment( segment "" ) )
            )
        )
    )
)


;; ---------------------------------------------------------------------------
;; Segments
;; ---------------------------------------------------------------------------

; segment of a drawing (edges, silkscreen, fabrication)
procedure( ibomDrawingSegment( segment width )
    let( ( angles )
        width = float( width )
        case( segment->objType
            ( "line"
                jsonObject(
                    "type"  "segment"
                    "start" ibomPoint( car( segment->startEnd ) )
                    "end"   ibomPoint( cadr( segment->startEnd ) )
                    "width" width
                )
            )
            ( "arc"
                if( segment->isCircle then
                    jsonObject(
                        "type"   "circle"
                        "start"  ibomPoint( segment->xy )
                        "radius" float( segment->radius )
                        "width"  width
                    )
                else
                    angles = ibomArcAngles( segment )
                    jsonObject(
                        "type"       "arc"
                        "start"      ibomPoint( segment->xy )
                        "radius"     float( segment->radius )
                        "startangle" car( angles )
                        "endangle"   cadr( angles )
                        "width"      width
                    )
                )
            )
            ( t
                warn( "exportJson: unknown segment type %L\n" segment->objType )
                nil
            )
        )
    )
)

; segment of a copper track; netName nil -> net of the segment
procedure( ibomTrackSegment( segment netName )
    let( ( net width angles )
        net = netName || ibomNetName( segment )
        width = float( segment->width )
        case( segment->objType
            ( "line"
                jsonObject(
                    "start" ibomPoint( car( segment->startEnd ) )
                    "end"   ibomPoint( cadr( segment->startEnd ) )
                    "width" width
                    "net"   net
                )
            )
            ( "arc"
                angles = ibomArcAngles( segment )
                jsonObject(
                    "center"     ibomPoint( segment->xy )
                    "startangle" car( angles )
                    "endangle"   cadr( angles )
                    "radius"     float( segment->radius )
                    "width"      width
                    "net"        net
                )
            )
            ( t
                warn( "exportJson: unknown segment type %L\n" segment->objType )
                nil
            )
        )
    )
)

; start and end angle of an arc in iBOM coordinates -> list( start end )
procedure( ibomArcAngles( segment )
    let( ( center start end angle1 angle2 startAngle endAngle )
        center = ibomPoint( segment->xy )
        start  = ibomPoint( car( segment->startEnd ) )
        end    = ibomPoint( cadr( segment->startEnd ) )
        angle1 = ibomAngle( center start )

        if( segment->isCircle then
            list( angle1 angle1 + 360.0 )
        else
            angle1 = ibomPositiveAngle( angle1 )
            angle2 = ibomPositiveAngle( ibomAngle( center end ) )

            if( segment->isClockwise then
                startAngle = angle1
                endAngle = angle2
            else
                startAngle = angle2
                endAngle = angle1
            )

            ; arc is a full circle, but not flagged as one
            when( startAngle == endAngle
                startAngle = startAngle + 360.0
            )
            list( startAngle endAngle )
        )
    )
)


;; ---------------------------------------------------------------------------
;; Polygons and texts
;; ---------------------------------------------------------------------------

procedure( ibomPolygon( shape )
    jsonObject(
        "type"    "polygon"
        "filled"  if( shape->fill then 1 else 0 )
        "width"   float( car( shape->segments )->width || 0.0 )
        "svgpath" ibomShapeSvg( shape )
    )
)

; text as drawing element, always exported as svg path:
; stroke text with line thickness, true type text as filled outline
procedure( ibomTextElement( obj textType )
    let( ( textBlock element )
        textBlock = obj->textBlock && axlGetParam( strcat( "paramTextBlock:" obj->textBlock ) )

        element = if( textBlock then
            jsonObject( "svgpath" ibomTextSvgPath( obj ) "thickness" float( textBlock->photoWidth ) )
        else
            jsonObject( "svgpath" ibomTextSvgPath( obj ) "fillrule" "evenodd" )
        )

        ; mark reference designator / value texts
        case( textType
            ( "refdes" nconc( element list( "ref" 1 ) ) )
            ( "value"  nconc( element list( "val" 1 ) ) )
        )
        element
    )
)

; text outline as svg path
procedure( ibomTextSvgPath( obj )
    let( ( (parts nil) first )
        if( obj->textBlock then
            ; stroke text: polylines
            foreach( pathList axlText2Lines( obj )
                foreach( path pathList
                    first = t
                    foreach( segment axlPathGetPathSegs( path )
                        parts = tconc( parts ibomSvgLine( first list( ibomPoint( segment->_endPoint ) ) ) )
                        first = nil
                    )
                )
            )
        else
            ; true type text: filled polygons with holes
            foreach( poly axlPolyFromDB( obj )
                parts = tconc( parts ibomSvgPolygon( poly->vertices ) )
                foreach( hole poly->holes
                    parts = tconc( parts ibomSvgPolygon( hole->vertices ) )
                )
            )
        )
        if( parts then buildString( car( parts ) " " ) else "" )
    )
)


;; ---------------------------------------------------------------------------
;; SVG paths
;; ---------------------------------------------------------------------------

; shape outline plus voids
procedure( ibomShapeSvg( shape )
    let( ( (parts nil) )
        parts = tconc( parts ibomSvgFromSegments( shape->segments ) )
        foreach( void shape->voids
            parts = tconc( parts ibomSvgFromSegments( void->segments ) )
        )
        buildString( car( parts ) " " )
    )
)

; closed path from db segments (lines and arcs)
procedure( ibomSvgFromSegments( segments )
    let( ( (parts nil) (first t) start end )
        foreach( segment segments
            start = ibomPoint( car( segment->startEnd ) )
            end   = ibomPoint( cadr( segment->startEnd ) )
            case( segment->objType
                ( "arc"
                    parts = tconc( parts ibomSvgArc( first ibomPoint( segment->xy ) list( start end )
                                                     segment->isClockwise segment->radius segment->isCircle ) )
                )
                ( "line"
                    parts = tconc( parts ibomSvgLine( first list( start end ) ) )
                )
                ( t
                    warn( "exportJson: unknown segment type %L\n" segment->objType )
                )
            )
            first = nil
        )
        strcat( if( parts then buildString( car( parts ) " " ) else "" ) " Z" )
    )
)

; closed path from a pad figure, relative to ( xOffset yOffset ), unrotated
procedure( ibomSvgFromFigure( figure xOffset yOffset rotation )
    let( ( segments count (index 0) (parts nil) endPoint previous startPoint arcCenter )
        segments = axlPathGetPathSegs( car( figure ) )
        count = length( segments )

        foreach( segment segments
            index = index + 1
            endPoint = ibomFigurePoint( segment->_endPoint xOffset yOffset rotation )

            if( segment->_arcCenter then
                ; an arc starts at the end point of the previous segment
                previous = if( index == 1 then nthelem( count segments ) else nthelem( index - 1 segments ) )
                startPoint = ibomFigurePoint( previous->_endPoint xOffset yOffset rotation )
                arcCenter = ibomFigurePoint( segment->_arcCenter xOffset yOffset rotation )
                parts = tconc( parts ibomSvgArc( index == 1 arcCenter list( startPoint endPoint )
                                                 segment->_arcClockwise nil startPoint == endPoint ) )
            else
                parts = tconc( parts ibomSvgLine( index == 1 list( endPoint ) ) )
            )
        )
        strcat( if( parts then buildString( car( parts ) " " ) else "" ) " Z" )
    )
)

; figure point -> iBOM coordinates relative to the pad, rotation undone
procedure( ibomFigurePoint( xy xOffset yOffset rotation )
    ibomRotateVector( list( xCoord( xy ) - xOffset, -yCoord( xy ) - yOffset ), rotation )
)

; closed polygon from vertices ( ( ( x y ) radius ) ... ) in Allegro coordinates
procedure( ibomSvgPolygon( vertices )
    let( ( (parts nil) (first t) )
        foreach( vertex vertices
            parts = tconc( parts ibomSvgLine( first list( ibomPoint( car( vertex ) ) ) ) )
            first = nil
        )
        parts = tconc( parts "Z" )
        buildString( car( parts ) " " )
    )
)

; "M x y L x y ..." for the first element of a path, "L x y ..." otherwise
procedure( ibomSvgLine( isFirst points )
    strcat(
        if( isFirst then "M " else "L " )
        buildString( mapcar( 'ibomSvgXY points ) " L " )
    )
)

; svg arc command; center and points in iBOM coordinates
procedure( ibomSvgArc( isFirst center startEnd isClockwise @optional (radius nil) (isCircle nil) )
    let( ( start end dx dy startAngle endAngle dAngle sweepFlag largeArcFlag path )
        start = car( startEnd )
        end = cadr( startEnd )

        ; angles are calculated with the y axis flipped back
        dx = xCoord( start ) - xCoord( center )
        dy = yCoord( center ) - yCoord( start )
        unless( radius
            radius = sqrt( dx * dx + dy * dy )
        )
        startAngle = ibomPositiveAngle( axlRadToDeg( atan2( dy dx ) ) )

        dx = xCoord( end ) - xCoord( center )
        dy = yCoord( center ) - yCoord( end )
        endAngle = ibomPositiveAngle( axlRadToDeg( atan2( dy dx ) ) )

        if( isClockwise then
            sweepFlag = "1"
            dAngle = if( startAngle > endAngle then startAngle - endAngle else startAngle + 360.0 - endAngle )
        else
            sweepFlag = "0"
            dAngle = if( startAngle > endAngle then endAngle + 360.0 - startAngle else endAngle - startAngle )
        )
        largeArcFlag = if( dAngle > 180.0 then "1" else "0" )

        path = if( isFirst then strcat( "M " ibomSvgXY( start ) " A" ) else "A" )

        ; a full circle cannot be one arc command: draw it as two halves
        when( isCircle
            end = list( xCoord( center ) - radius, yCoord( center ) )
        )

        ; A rx ry x-axis-rotation large-arc-flag sweep-flag x y
        path = buildString( list( path ibomNum( radius ) ibomNum( radius ) "0"
                                  largeArcFlag sweepFlag ibomSvgXY( end ) ) " " )

        when( isCircle
            path = buildString( list( path "A" ibomNum( radius ) ibomNum( radius ) "0"
                                      largeArcFlag sweepFlag ibomSvgXY( start ) ) " " )
        )
        path
    )
)


;; ---------------------------------------------------------------------------
;; Helpers
;; ---------------------------------------------------------------------------

; Allegro point -> iBOM point (y axis inverted)
procedure( ibomPoint( xy )
    list( float( xCoord( xy ) ), float( -yCoord( xy ) ) )
)

procedure( ibomSvgXY( xy )
    strcat( ibomNum( xCoord( xy ) ) " " ibomNum( yCoord( xy ) ) )
)

procedure( ibomNum( value )
    jsonEncodeFloat( value ibomFloatFormat )
)

; angle of the vector center -> point in degrees
procedure( ibomAngle( center point )
    axlRadToDeg( atan2( yCoord( point ) - yCoord( center ), xCoord( point ) - xCoord( center ) ) )
)

procedure( ibomPositiveAngle( angle )
    if( angle < 0 then angle + 360.0 else angle )
)

; rotate a vector around 0:0 by angle (degrees)
procedure( ibomRotateVector( point angle )
    let( ( (rad axlDegToRad( angle )) )
        list(
            car( point ) * cos( rad ) - cadr( point ) * sin( rad ),
            car( point ) * sin( rad ) + cadr( point ) * cos( rad )
        )
    )
)

procedure( ibomNetName( obj )
    let( ( (name obj->net->name) )
        if( stringp( name ) then name else "" )
    )
)

; append element to a tconc structure, nil elements are skipped
procedure( ibomAdd( items element )
    if( element then tconc( items element ) else items )
)

; append element to the tconc structure stored in tbl[key]
procedure( ibomTableAdd( tbl key element )
    when( element
        tbl[key] = tconc( tbl[key] element )
    )
)

; select all objects of the given find types on one layer
procedure( ibomSelectOnLayer( layer findTypes )
    let( ( objects )
        axlClearSelSet()
        axlVisibleDesign( nil )
        axlVisibleLayer( layer t )
        axlSetFindFilter( ?enabled cons( "noall" findTypes ) ?onButtons findTypes )
        axlAddSelectAll()
        objects = axlGetSelSet()
        axlClearSelSet()
        objects
    )
)
