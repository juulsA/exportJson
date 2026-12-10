# JSON export for Allegro PCB designs
**Skill script for Allegro PCB Designer to generate a JSON file representing the design.**

The generated json file complies to the [schema](https://github.com/openscopeproject/InteractiveHtmlBom/tree/master/InteractiveHtmlBom/ecad/schema), that is needed to generate the [InteractiveHtmlBom](https://github.com/openscopeproject/InteractiveHtmlBom).

[A demo is worth a thousand words.](https://openscopeproject.org/InteractiveHtmlBomDemo/)

## Files
| file | description |
| ------ | ------ |
| `exportJson.il` | the export script |
| `jsonDecode.il` | JSON parser for SKILL, used to read the configuration file |
| `jsonEncode.il` | JSON writer for SKILL, used to write the export file |
| `config.json` | default configuration, template for your own configuration |

## Prerequisites
To make the skill script available for use, you need to copy the three `.il` files to your local skill directory ( usually your installation path + `\share\pcb\etc` ) or the skill directory in the `$CDS_SITE` path. Append them to the `allegro.ilinit` file or load them manually via the skill load command ( type `set telskill` into the command line ). The files must be loaded in this order:
```
load( "path/jsonDecode.il" )
load( "path/jsonEncode.il" )
load( "path/exportJson.il" )
```

## Usage
The export is configured by a [JSON file](config.json). Copy the delivered `config.json`, adapt it to your needs and pass it to the `exportJson` function:
```
    exportJson( ?config "path/config.json" )
```
Typing `exportJson + enter` in the command line exports the design with the built-in default configuration, which is identical to the delivered `config.json`.

A directory named `json` is created in your project folder containing the `.json` file. The file is named after the project ( optional: + "_" + "variant" ).

If `revision` or `company` are not set in the configuration file, they are asked for during the export.

## Configuration file
The configuration file has the following sections. Missing sections or keys are taken from the built-in default, so a configuration file only needs to contain the values you want to change.

| section | description |
| ------ | ------ |
| `silkscreen` | layers exported as silkscreen (`F`/`B`), and the layers of reference designators (`refdes`) and values (`value`) |
| `fabrication` | layers exported as fabrication layer, same structure as `silkscreen` |
| `boardOutline` | layers of the board outline (`layers`) and the cutouts (`cutouts`) |
| `placeBound` | place bound layers (`F`/`B`) used for the footprint bounding boxes |
| `settings` | export options, see [Settings](#settings) |
| `metadata` | `revision` and `company`, an empty string means: ask during the export |
| `bom` | value property, exported properties and pin 1 names, see [Components](#components) |

A template with the built-in default configuration can also be written by:
```
    exportJsonWriteDefaultConfig( "myConfig.json" )
```

### Settings
| setting | description | default |
| ------ | ------ | ------ |
| `exportInnerLayers` | exports the inner layers | `false` |
| `renderViaHoles` | render via holes | `true` |
| `excludeDNP` | all fabrication and silkscreen data of an unplaced component are ignored | `false` |
| `exportCopperTexts` | export texts on copper layers | `true` |
| `exportThieving` | export copper thieving | `true` |
| `exportNoNetCopper` | export lines on copper layers without net | `true` |
| `pcbLinewidth` | linewidth of the board outline, see [Linewidths](#linewidths) | `"design"` |
| `fabricationLayerLinewidth` | linewidth of the fabrication layer | `"design"` |
| `silkscreenLayerLinewidth` | linewidth of the silkscreen layer | `"design"` |
| `marginTop`, `marginRight`, `marginBottom`, `marginLeft` | extra spacing around the board, see [Margin](#margin) | `0.0` |
| `precision` | number of decimal places of coordinates (0 ... 12) | `6` |
| `prettyPrint` | indented output; `false` writes a compact file | `true` |
| `variantFile` | path of the variant list | `"Variants.lst"` |
| `outputDir` | output directory, absolute or relative to the working directory | `"json"` |
| `dummyNetName` | name of the dummy nets that are exported as copper, `""` = none | `"Dummy"` |

### Linewidths
By default (`"design"`), every segment keeps its linewidth from the pcb design. To use a different and consistent linewidth, set a number instead, e.g. a linewidth of 0.1 unit for the pcb outline and 0.2 unit for the fabrication and silkscreen layer:
```json
"pcbLinewidth": 0.1,
"fabricationLayerLinewidth": 0.2,
"silkscreenLayerLinewidth": 0.2
```

### Margin
The extents of the board are defined by the pcb's minimum and maximum x/y values. The margin settings add extra spacing around the board for displaying, e.g. 20.0 unit in all four directions:
```json
"marginTop": 20.0,
"marginRight": 20.0,
"marginBottom": 20.0,
"marginLeft": 20.0
```

## Variants and alternate parts
If no variant list ( `variantFile` setting, default: `Variants.lst` ) is present in the `allegro` directory, a warning is displayed in the command prompt and all components are considered in the json file; otherwise a json file for each variant is created and the `DNP` field in the `extra_fields` is set to mark unplaced components.
When an alternate part is used, the value of the part is changed to the value of the alternate part.

With the setting `"excludeDNP": true`, all fabrication and silkscreen data of an unplaced component are ignored.

Parts with no reference designator assigned are not included in the interactive BOM.

## Components
The `bom` section of the configuration file controls the component data:

| key | description | default |
| ------ | ------ | ------ |
| `valueProperty` | property used as component value (case insensitive) | `"VALUE"` |
| `extraFields` | properties added to the `extra_fields`; an empty list adds all properties | `[]` |
| `pin1Names` | pin numbers marked as pin 1 | `["1", "A", "A1"]` |

By default, any custom property assigned to a component is added to the `extra_fields`. To keep the BOM clear, the exported properties can be limited, e.g. `"extraFields": ["MPN", "MANUFACTURER"]`.

## Default Layer Mapping
Without a configuration file, the following layers are considered for file creation:

| ibom | allegro |
| ------ | ------ |
| edges | design outline<br>BOARD GEOMETRY/OUTLINE<br>BOARD GEOMETRY/CUTOUT |
| fabrication | BOARD GEOMETRY/ASSEMBLY_TOP<br>BOARD GEOMETRY/ASSEMBLY_BOTTOM<br>PACKAGE GEOMETRY/ASSEMBLY_TOP<br>PACKAGE GEOMETRY/ASSEMBLY_BOTTOM<br>REF DES/ASSEMBLY_TOP<br>REF DES/ASSEMBLY_BOTTOM<br>COMPONENT VALUE/ASSEMBLY_TOP<br>COMPONENT VALUE/ASSEMBLY_BOTTOM |
| silkscreen | BOARD GEOMETRY/SILKSCREEN_TOP<br>BOARD GEOMETRY/SILKSCREEN_BOTTOM<br>PACKAGE GEOMETRY/SILKSCREEN_TOP<br>PACKAGE GEOMETRY/SILKSCREEN_BOTTOM<br>REF DES/SILKSCREEN_TOP<br>REF DES/SILKSCREEN_BOTTOM<br>COMPONENT VALUE/SILKSCREEN_TOP<br>COMPONENT VALUE/SILKSCREEN_BOTTOM |
| footprint bounding box | PACKAGE GEOMETRY/PLACE_BOUND_TOP<br>PACKAGE GEOMETRY/PLACE_BOUND_BOTTOM |

## Function arguments
Single values can also be passed directly to the `exportJson` function. They take priority over the configuration file, e.g. for a one-off export or to pass the revision from your own script:
```
    exportJson( ?config "path/config.json" ?rev "B" ?company "name" )
```
Available arguments: `?config`, `?rev`, `?company`, `?exportInnerLayers`, `?renderViaHoles`, `?excludeDNP`, `?pcbLinewidth`, `?fabricationLayerLinewidth`, `?silkscreenLayerLinewidth` and `?margin` ( `list( '( left bottom ) '( right top ) )` ).

Every option is resolved in this order: function argument, configuration file, built-in default.

## JSON helpers
`jsonDecode.il` and `jsonEncode.il` can also be used independently of the export:
```
    data = jsonDecode( "file.json" )                ; objects -> tables, arrays -> lists
    data->settings->precision                       ; access values
    jsonEncode( data "out.json" )                   ; write data as JSON
    jsonEncode( jsonObject( "a" 1 "b" list( 1 2 ) ) "out.json" )   ; ordered object
```

## Call interactive HTML BOM from allegro
If you want to export the json file and convert it to the ibom in one step, you can use the code snippet below to write your own script.
For `ibomArgs` see [command line options](https://github.com/openscopeproject/InteractiveHtmlBom/wiki/Usage#command-line-options).
```
ibomSourcePath = ...

when( ibomSourcePath
    ibomPythonFile = strcat( ibomSourcePath "generate_interactive_bom.py" )
)

ibomArgs = "--name %f --dnp-field DNP --show-fabrication --hide-silkscreen --dest-dir ../ibom --layer-view F --dark-mode --no-browser"

workingDir = getWorkingDir()

; list create files in json directory
files = getDirFiles( "json" )

foreach( file files
    subStrings = parseString( file "." )

    ; if file is json file
    when( car( last( subStrings ) ) == "json"
        fullFilePath = strcat( "\"" buildString( list( workingDir "json" file ) "/" ) "\"" )
        command = buildString( list( "python" ibomPythonFile fullFilePath ibomArgs ) )
        result = shell( command )

        unless( result
            axlUIConfirm( "Error during ibom generation ..." 'error )
        )
    )
)
axlUIConfirm( "Process finished!" 'info )
```

## Example
As an example I have done the json export and the ibom creation for the [AD-FMCOMMS3-EBZ](https://wiki.analog.com/resources/eval/user-guides/ad-fmcomms3-ebz/hardware) design, which `.brd` file is freely accessible.

## Credits
The current version of the SKILL code (`exportJson.il`, `jsonDecode.il`, `jsonEncode.il`) was written with Claude (Anthropic AI assistant) as a rewrite of my original implementation. The geometry handling (arcs, SVG paths, footprint bounding boxes, pads) follows the original implementation.
