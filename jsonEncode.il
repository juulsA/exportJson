;; ===========================================================================
;; jsonEncode.il  -  JSON writer for Cadence SKILL (Allegro)
;;
;; Written with Claude (Anthropic AI assistant).
;; Counterpart to jsonDecode.il.
;;
;; Mapping SKILL -> JSON
;;   association table           -> object  (keys sorted alphabetically)
;;   jsonObject( "k" v ... )     -> object  (keys in the given order)
;;   list                        -> array
;;   string                      -> string  (escaped: \" \\ \n \t control chars)
;;   integer                     -> number
;;   float                       -> number  (trailing zeros removed: 1.500000 -> 1.5)
;;   t, 'true                    -> true
;;   'false                      -> false
;;   'null                       -> null
;;   nil                         -> ?nilAs: 'null (default), 'false, 'array ([]) or 'object ({})
;;   other symbols               -> string with the symbol name
;;
;; nil is ambiguous in SKILL (false, null, empty list). Use ?nilAs to choose
;; what it means for your data, and the symbols 'false / 'null where needed.
;; Round trip: jsonDecode( file ?falseValue 'false ?nullValue 'null ) gives
;; data that jsonEncode writes back unchanged (except empty arrays -> ?nilAs).
;;
;; Usage
;;   jsonEncode( data "out.json" )                    ; pretty printed, 2 spaces
;;   jsonEncode( data "out.json" ?indent "\t" )       ; indent with tabs
;;   jsonEncode( data "out.json" ?pretty nil )        ; compact, one line
;;   jsonEncode( data "out.json" ?nilAs 'array )      ; nil -> []
;;   str = jsonEncodeString( data )
;;
;;   data = jsonObject(
;;       "name"  "R1"
;;       "pos"   list( 1.5 -2.0 )
;;       "dnp"   'false
;;   )
;; ===========================================================================


;; ---------------------------------------------------------------------------
;; Public functions
;; ---------------------------------------------------------------------------

; Ordered JSON object: jsonObject( "key1" value1 "key2" value2 ... )
; Further members can be appended with nconc( obj list( "key" value ) ).
procedure( jsonObject( @rest keysAndValues )
    unless( mod( length( keysAndValues ) 2 ) == 0
        error( "jsonObject: key/value pairs expected, got an odd number of arguments\n" )
    )
    cons( 'jsonObject keysAndValues )
)

procedure( jsonObjectp( obj )
    listp( obj ) && car( obj ) == 'jsonObject
)

; Write data as JSON to a file
procedure( jsonEncode( data file @key (pretty t) (indent "  ") (nilAs 'null) (floatFormat "%.6f") )
    let( ( port p )
        port = outfile( file )
        unless( port
            error( "jsonEncode: cannot open file '%s' for writing\n" file )
        )
        ; make sure the port is closed even if an error occurs
        unwindProtect(
            progn(
                p = jsonEncodeMakeState( port pretty indent nilAs floatFormat )
                jsonEncodeValue( p data )
                jsonEncodeEmit( p "\n" )
                jsonEncodeFlush( p )
            )
            close( port )
        )
        t
    )
)

; Return data as JSON string
procedure( jsonEncodeString( data @key (pretty t) (indent "  ") (nilAs 'null) (floatFormat "%.6f") )
    let( ( p )
        p = jsonEncodeMakeState( nil pretty indent nilAs floatFormat )
        jsonEncodeValue( p data )
        jsonEncodeFlush( p )
    )
)

; Format a float as JSON number, without trailing zeros
procedure( jsonEncodeFloat( value @optional (format "%.6f") )
    let( ( str )
        str = sprintf( nil format float( value ) )
        ; NaN and infinity are not valid JSON
        when( nindex( lowerCase( str ) "n" )
            error( "jsonEncode: cannot encode number %L\n" value )
        )
        ; 1.500000 -> 1.5, 2.000000 -> 2
        when( nindex( str "." ) && !nindex( lowerCase( str ) "e" )
            str = pcreReplace( jsonEncodeTrimZerosRe str "" 0 )
        )
        if( str == "-0" then "0" else str )
    )
)

jsonEncodeTrimZerosRe = pcreCompile( "\\.?0+$" )


;; ---------------------------------------------------------------------------
;; Output handling
;; ---------------------------------------------------------------------------

; encoder state as a DPL, passed to all helper functions
procedure( jsonEncodeMakeState( port pretty indent nilAs floatFormat )
    unless( member( nilAs '(null false array object) )
        error( "jsonEncode: ?nilAs must be 'null, 'false, 'array or 'object\n" )
    )
    list( nil
        'port        port
        'parts       nil
        'count       0
        'pretty      pretty
        'indent      indent
        'depth       0
        'nilAs       nilAs
        'floatFormat floatFormat
        'indentCache makeTable( "jsonIndent" nil )
        'specialRe   pcreCompile( "[\"\\\\\\x01-\\x1f]" )
    )
)

; collect output pieces; written to the port in chunks (no huge strings)
procedure( jsonEncodeEmit( p str )
    p->parts = tconc( p->parts str )
    p->count = p->count + 1
    when( p->port && p->count >= 1000
        jsonEncodeFlush( p )
    )
)

; file mode: write collected pieces to the port
; string mode: return everything as one string
procedure( jsonEncodeFlush( p )
    let( ( text )
        text = if( p->parts then buildString( car( p->parts ) "" ) else "" )
        if( p->port then
            fprintf( p->port "%s" text )
            p->parts = nil
            p->count = 0
            t
        else
            text
        )
    )
)

; line break plus indentation (pretty mode only)
procedure( jsonEncodeNewline( p )
    let( ( cache str )
        when( p->pretty
            cache = p->indentCache
            str = cache[p->depth]
            unless( str
                str = "\n"
                for( i 1 p->depth
                    str = strcat( str p->indent )
                )
                cache[p->depth] = str
            )
            jsonEncodeEmit( p str )
        )
    )
)


;; ---------------------------------------------------------------------------
;; Encoder
;; ---------------------------------------------------------------------------

procedure( jsonEncodeValue( p value )
    cond(
        ( null( value )
            case( p->nilAs
                ( null   jsonEncodeEmit( p "null" ) )
                ( false  jsonEncodeEmit( p "false" ) )
                ( array  jsonEncodeEmit( p "[]" ) )
                ( object jsonEncodeEmit( p "{}" ) )
            )
        )
        ( value == t
            jsonEncodeEmit( p "true" )
        )
        ( stringp( value )
            jsonEncodeEmit( p jsonEncodeQuote( p value ) )
        )
        ( fixp( value )
            jsonEncodeEmit( p sprintf( nil "%d" value ) )
        )
        ( floatp( value )
            jsonEncodeEmit( p jsonEncodeFloat( value p->floatFormat ) )
        )
        ( symbolp( value )
            case( value
                ( true  jsonEncodeEmit( p "true" ) )
                ( false jsonEncodeEmit( p "false" ) )
                ( null  jsonEncodeEmit( p "null" ) )
                ( t     jsonEncodeEmit( p jsonEncodeQuote( p get_pname( value ) ) ) )
            )
        )
        ( tablep( value )
            jsonEncodeMembers( p jsonEncodeTablePairs( value ) )
        )
        ( jsonObjectp( value )
            jsonEncodeMembers( p jsonEncodeObjectPairs( value ) )
        )
        ( listp( value )
            jsonEncodeArray( p value )
        )
        ( t
            error( "jsonEncode: cannot encode value %L of type %L\n" value type( value ) )
        )
    )
)

procedure( jsonEncodeArray( p items )
    let( ( (first t) inline )
        ; arrays of plain values ([x, y], ["F"]) stay on one line
        inline = !p->pretty || forall( item items !tablep( item ) && !( listp( item ) && item ) )
        jsonEncodeEmit( p "[" )
        p->depth = p->depth + 1
        foreach( item items
            unless( first
                jsonEncodeEmit( p if( inline && p->pretty then ", " else "," ) )
            )
            unless( inline
                jsonEncodeNewline( p )
            )
            jsonEncodeValue( p item )
            first = nil
        )
        p->depth = p->depth - 1
        unless( inline
            jsonEncodeNewline( p )
        )
        jsonEncodeEmit( p "]" )
    )
)

; pairs: list of ( key value )
procedure( jsonEncodeMembers( p pairs )
    let( ( (first t) )
        if( null( pairs ) then
            jsonEncodeEmit( p "{}" )
        else
            jsonEncodeEmit( p "{" )
            p->depth = p->depth + 1
            foreach( pair pairs
                unless( first
                    jsonEncodeEmit( p "," )
                )
                jsonEncodeNewline( p )
                jsonEncodeEmit( p jsonEncodeQuote( p jsonEncodeKey( car( pair ) ) ) )
                jsonEncodeEmit( p if( p->pretty then ": " else ":" ) )
                jsonEncodeValue( p cadr( pair ) )
                first = nil
            )
            p->depth = p->depth - 1
            jsonEncodeNewline( p )
            jsonEncodeEmit( p "}" )
        )
    )
)

; table -> list of ( key value ), sorted by key
procedure( jsonEncodeTablePairs( tbl )
    let( ( (keys nil) )
        foreach( key tbl
            keys = cons( key keys )
        )
        keys = sort( keys lambda( ( a b ) alphalessp( jsonEncodeKey( a ) jsonEncodeKey( b ) ) ) )
        mapcar( lambda( ( key ) list( key tbl[key] ) ) keys )
    )
)

; ( jsonObject k1 v1 k2 v2 ... ) -> list of ( key value ), original order
procedure( jsonEncodeObjectPairs( obj )
    let( ( (rest cdr( obj )) (pairs nil) )
        while( rest
            pairs = tconc( pairs list( car( rest ) cadr( rest ) ) )
            rest = cddr( rest )
        )
        car( pairs )
    )
)

procedure( jsonEncodeKey( key )
    cond(
        ( stringp( key ) key )
        ( symbolp( key ) get_pname( key ) )
        ( fixp( key )    sprintf( nil "%d" key ) )
        ( floatp( key )  jsonEncodeFloat( key ) )
        ( t error( "jsonEncode: invalid object key %L\n" key ) )
    )
)

; string -> quoted JSON string
procedure( jsonEncodeQuote( p str )
    ; fast path: nothing to escape
    if( pcreMatchp( p->specialRe str ) then
        strcat( "\"" jsonEncodeEscape( str ) "\"" )
    else
        strcat( "\"" str "\"" )
    )
)

procedure( jsonEncodeEscape( str )
    let( ( (parts nil) (start 1) (len strlen( str )) c esc )
        for( i 1 len
            c = charToInt( getchar( str i ) )
            esc = cond(
                ( c == 34  "\\\"" )                     ; "
                ( c == 92  "\\\\" )                     ; backslash
                ( c == 10  "\\n" )
                ( c == 13  "\\r" )
                ( c == 9   "\\t" )
                ( c == 8   "\\b" )
                ( c == 12  "\\f" )
                ( c >= 0 && c < 32  sprintf( nil "\\u%04x" c ) )
                ( t nil )
            )
            when( esc
                when( i > start
                    parts = tconc( parts substring( str start i - start ) )
                )
                parts = tconc( parts esc )
                start = i + 1
            )
        )
        when( start <= len
            parts = tconc( parts substring( str start len - start + 1 ) )
        )
        buildString( car( parts ) "" )
    )
)
