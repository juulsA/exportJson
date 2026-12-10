;; ===========================================================================
;; jsonDecode.il  -  JSON parser for Cadence SKILL (Allegro)
;;
;; Recursive parser that reads the input character by character. It does not
;; depend on line breaks or indentation (minified JSON works as well).
;;
;; Mapping JSON -> SKILL
;;   object  {}  -> association table   (access as before: json->key->sub)
;;   array   []  -> list                (arbitrarily nested, objects included)
;;   string      -> string              (escapes \" \\ \n \t \uXXXX ... are resolved)
;;   number      -> integer or float    (1 -> 1, 1.5 / 1e3 -> float)
;;   true        -> t
;;   false       -> ?falseValue  (default nil)
;;   null        -> ?nullValue   (default nil)
;;
;; Usage
;;   json = jsonDecode( "config.json" )
;;   json = jsonDecode( "config.json" ?falseValue 'false ?nullValue 'null )
;;   json = jsonDecode( "config.json" ?stringKeys t )   ; string keys: json["my key"]
;;   json = jsonDecodeString( "{\"a\": [1, 2, {\"b\": true}]}" )
;; ===========================================================================


;; ---------------------------------------------------------------------------
;; Public functions
;; ---------------------------------------------------------------------------

procedure( jsonDecode( file @key (falseValue nil) (nullValue nil) (stringKeys nil) )
    let( ( port lines )
        port = infile( file )
        unless( port
            error( "jsonDecode: cannot open file '%s'\n" file )
        )
        ; make sure the port is closed even if an error occurs
        unwindProtect(
            let( ( line )
                while( gets( line port )
                    lines = tconc( lines line )
                )
            )
            close( port )
        )
        jsonDecodeString( buildString( car( lines ) "" )
            ?falseValue falseValue
            ?nullValue  nullValue
            ?stringKeys stringKeys
        )
    )
)

procedure( jsonDecodeString( text @key (falseValue nil) (nullValue nil) (stringKeys nil) )
    let( ( p result )
        ; parser state as a DPL, passed to all helper functions
        p = list( nil
            'str        text
            'pos        1
            'len        strlen( text )
            'falseVal   falseValue
            'nullVal    nullValue
            'stringKeys stringKeys
            'numRe      pcreCompile( "^-?(0|[1-9][0-9]*)([.][0-9]+)?([eE][+-]?[0-9]+)?$" )
        )
        result = jsonDecodeValue( p )
        jsonDecodeSkipWs( p )
        when( p->pos <= p->len
            jsonDecodeError( p "unexpected characters after end of JSON" )
        )
        result
    )
)


;; ---------------------------------------------------------------------------
;; Helper functions
;; ---------------------------------------------------------------------------

; ASCII code of the current character, nil at end of text
procedure( jsonDecodePeek( p )
    if( p->pos <= p->len then
        charToInt( getchar( p->str p->pos ) )
    else
        nil
    )
)

; single character (ASCII code) as string
procedure( jsonDecodeCharStr( code )
    get_pname( intToChar( code ) )
)

; error message with line and column
procedure( jsonDecodeError( p msg )
    let( ( (line 1) (col 1) )
        for( i 1 min( p->pos p->len + 1 ) - 1
            if( charToInt( getchar( p->str i ) ) == 10 then
                line = line + 1
                col  = 1
            else
                col = col + 1
            )
        )
        error( "jsonDecode: %s (line %d, column %d)\n" msg line col )
    )
)

; skip space, tab, LF, CR
procedure( jsonDecodeSkipWs( p )
    let( ( c )
        while( (c = jsonDecodePeek( p )) && member( c '(32 9 10 13) )
            p->pos = p->pos + 1
        )
    )
)

; expect a specific character (after optional whitespace)
procedure( jsonDecodeExpect( p code what )
    jsonDecodeSkipWs( p )
    unless( jsonDecodePeek( p ) == code
        jsonDecodeError( p sprintf( nil "'%s' expected" what ) )
    )
    p->pos = p->pos + 1
)


;; ---------------------------------------------------------------------------
;; Parser
;; ---------------------------------------------------------------------------

procedure( jsonDecodeValue( p )
    let( ( c )
        jsonDecodeSkipWs( p )
        c = jsonDecodePeek( p )
        cond(
            ( null( c )   jsonDecodeError( p "unexpected end of input" ) )
            ( c == 123    jsonDecodeObject( p ) )                         ; {
            ( c == 91     jsonDecodeArray( p ) )                          ; [
            ( c == 34     jsonDecodeStringValue( p ) )                    ; "
            ( c == 116    jsonDecodeLiteral( p "true"  t ) )              ; t
            ( c == 102    jsonDecodeLiteral( p "false" p->falseVal ) )    ; f
            ( c == 110    jsonDecodeLiteral( p "null"  p->nullVal ) )     ; n
            ( c == 45 || (c >= 48 && c <= 57)  jsonDecodeNumber( p ) )    ; - 0-9
            ( t
                jsonDecodeError( p sprintf( nil "unexpected character '%s'" jsonDecodeCharStr( c ) ) )
            )
        )
    )
)

procedure( jsonDecodeObject( p )
    let( ( (tbl makeTable( "json" nil )) (done nil) key )
        p->pos = p->pos + 1                                 ; {
        jsonDecodeSkipWs( p )
        if( jsonDecodePeek( p ) == 125 then                 ; empty object {}
            p->pos = p->pos + 1
        else
            while( !done
                jsonDecodeSkipWs( p )
                unless( jsonDecodePeek( p ) == 34
                    jsonDecodeError( p "quoted key expected" )
                )
                key = jsonDecodeStringValue( p )
                jsonDecodeExpect( p 58 ":" )
                tbl[ if( p->stringKeys then key else concat( key ) ) ] = jsonDecodeValue( p )
                jsonDecodeSkipWs( p )
                case( jsonDecodePeek( p )
                    ( 44  p->pos = p->pos + 1 )                 ; ,
                    ( 125 p->pos = p->pos + 1  done = t )       ; }
                    ( t   jsonDecodeError( p "',' or '}' expected" ) )
                )
            )
        )
        tbl
    )
)

procedure( jsonDecodeArray( p )
    let( ( (items nil) (done nil) )
        p->pos = p->pos + 1                                 ; [
        jsonDecodeSkipWs( p )
        if( jsonDecodePeek( p ) == 93 then                  ; empty array []
            p->pos = p->pos + 1
        else
            while( !done
                items = tconc( items jsonDecodeValue( p ) )
                jsonDecodeSkipWs( p )
                case( jsonDecodePeek( p )
                    ( 44 p->pos = p->pos + 1 )                  ; ,
                    ( 93 p->pos = p->pos + 1  done = t )        ; ]
                    ( t  jsonDecodeError( p "',' or ']' expected" ) )
                )
            )
        )
        car( items )
    )
)

procedure( jsonDecodeStringValue( p )
    let( ( (parts nil) (done nil) start c )
        p->pos = p->pos + 1                                 ; opening "
        start = p->pos
        while( !done
            c = jsonDecodePeek( p )
            cond(
                ( null( c )
                    jsonDecodeError( p "unterminated string" )
                )
                ( c == 34                                       ; closing "
                    when( p->pos > start
                        parts = tconc( parts substring( p->str start p->pos - start ) )
                    )
                    p->pos = p->pos + 1
                    done = t
                )
                ( c == 92                                       ; backslash
                    when( p->pos > start
                        parts = tconc( parts substring( p->str start p->pos - start ) )
                    )
                    p->pos = p->pos + 1
                    c = jsonDecodePeek( p )
                    parts = tconc( parts
                        case( c
                            ( 34  "\"" )
                            ( 92  "\\" )
                            ( 47  "/" )
                            ( 98  jsonDecodeCharStr( 8 ) )      ; \b
                            ( 102 jsonDecodeCharStr( 12 ) )     ; \f
                            ( 110 jsonDecodeCharStr( 10 ) )     ; \n
                            ( 114 jsonDecodeCharStr( 13 ) )     ; \r
                            ( 116 jsonDecodeCharStr( 9 ) )      ; \t
                            ( 117 jsonDecodeUnicode( p ) )      ; \uXXXX
                            ( t   jsonDecodeError( p "invalid escape sequence" ) )
                        )
                    )
                    p->pos = p->pos + 1
                    start = p->pos
                )
                ( t
                    p->pos = p->pos + 1
                )
            )
        )
        if( car( parts ) then buildString( car( parts ) "" ) else "" )
    )
)

; \uXXXX -> UTF-8. Called with pos on the 'u', returns with pos on the last hex digit.
; Surrogate pairs (emoji etc.) are not combined.
procedure( jsonDecodeUnicode( p )
    let( ( (code 0) c d )
        for( i 1 4
            p->pos = p->pos + 1
            c = jsonDecodePeek( p )
            d = cond(
                ( null( c )              nil )
                ( c >= 48 && c <= 57     c - 48 )   ; 0-9
                ( c >= 65 && c <= 70     c - 55 )   ; A-F
                ( c >= 97 && c <= 102    c - 87 )   ; a-f
                ( t                      nil )
            )
            unless( d  jsonDecodeError( p "invalid \\u escape sequence" ) )
            code = code * 16 + d
        )
        cond(
            ( code < 128
                jsonDecodeCharStr( code )
            )
            ( code < 2048
                strcat( jsonDecodeCharStr( 192 + code / 64 )
                        jsonDecodeCharStr( 128 + mod( code 64 ) ) )
            )
            ( t
                strcat( jsonDecodeCharStr( 224 + code / 4096 )
                        jsonDecodeCharStr( 128 + mod( code / 64 64 ) )
                        jsonDecodeCharStr( 128 + mod( code 64 ) ) )
            )
        )
    )
)

procedure( jsonDecodeNumber( p )
    let( ( (start p->pos) c numStr )
        ; collect all characters that can appear in a number: - + . e E 0-9
        while( (c = jsonDecodePeek( p ))
               && (member( c '(45 43 46 101 69) ) || (c >= 48 && c <= 57))
            p->pos = p->pos + 1
        )
        numStr = substring( p->str start p->pos - start )
        unless( pcreMatchp( p->numRe numStr )
            p->pos = start
            jsonDecodeError( p sprintf( nil "invalid number '%s'" numStr ) )
        )
        if( nindex( numStr "." ) || nindex( numStr "e" ) || nindex( numStr "E" ) then
            atof( numStr )
        else
            atoi( numStr )
        )
    )
)

procedure( jsonDecodeLiteral( p word value )
    let( ( (n strlen( word )) )
        unless( p->pos + n - 1 <= p->len && substring( p->str p->pos n ) == word
            jsonDecodeError( p sprintf( nil "'%s' expected" word ) )
        )
        p->pos = p->pos + n
        value
    )
)
