class_name MainLoopManager
extends Node


const debug := false

static var random = RandomNumberGenerator.new()


#const CONTROL_PANEL := "https://casson-projects-2021.github.io/facet-scope/godot_map_bridge_control_panel.html"
const CONTROL_PANEL := "https://cliente.fablefacet.com/map_bridge.html"

# aspect: first state, app initializes opening page on github to detect if tampermonkey is installed
var state_ := "opening"

# aspect: para disparar eventos q devem rodar em intervalos de tempo, nao a cada frame
var elapsed_seconds : float = 0.0

signal status_updated( new_text: String )
signal manager_tick_1s( new_text: String )

var networkManager : NetworkManager = NetworkManager.new()
var signaler : Signaler = Signaler.new()

var terrain : TerrainManager = null
var roads : RoadsManager = null
var buildings : BuildingsManager  = null


# Called when the node enters the scene tree for the first time.
func _ready() -> void:
    # registra a si mesmo como manager do main loop
    var tree = Engine.get_main_loop() as SceneTree
    tree.current_scene.set_meta( "manager", self )

    signaler.state_change_requested.connect( _on_state_change_requested )
    tree.current_scene.set_meta( "signaler", signaler )

    #RenderingServer.set_debug_generate_wireframes( true )

    if FileAccess.file_exists( "user://gaz_burg_data.json" ):
        print( "deleting old city JSON from user folder" )
        DirAccess.remove_absolute( "user://gaz_burg_data.json" )

    # aspect: aguarda todo o ambiente estar pronto e informa (broadcast) a 1a mudança de estado do manager
    call_deferred( "_manager_ready_broadcast" )


func _manager_ready_broadcast() -> void:
    status_updated.emit( state_ )
    networkManager.open({ "walls": %walls })


# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process( delta: float ) -> void:
    elapsed_seconds += delta

    if elapsed_seconds > 1.0:
        if debug:
            print( "disparando o tick 1s" )
        manager_tick_1s.emit( state_ )
        networkManager.poll( elapsed_seconds )

        elapsed_seconds = 0.0


func _on_state_change_requested( new_state : String, payload : Dictionary ) -> bool:
    var found := true

    if new_state.contains( char( 30 )):
        new_state = new_state.substr( new_state.find( char( 30 )) + 1 )

    print( "state_change_requested to new state ", new_state )

    match new_state:
        "browser_connected":
            state_ = "browser_connected"

        "burg":
            state_ = "burg"

            #if terrain == null:
            #    terrain = TerrainManager.new()
            var _centro_mapa := Vector3.ZERO #terrain.draw_simple_ground()

            # start pseudo random deterministic sequence for this burg
            random.seed = Database.map_seed

            if roads == null:
                roads = RoadsManager.new()

            if buildings == null:
                buildings = BuildingsManager.new()

            roads.draw_simple_roads()
            %walls.generate( roads )        # to see if walls intercept roads
            buildings.generate_buildings({ "walls": %walls, "nobles": %nobles })
            #buildings.draw_simple_buildings( roads )
            # buildings.draw_simple_blocks({ "masters": true })

            #print( "Centro estimado do mapa: ", _centro_mapa )

            # Posiciona a câmera no alto, olhando exatamente para o centro do burgo
            #%camera_3d.global_position = Vector3( _centro_mapa.x, 300.0, _centro_mapa.z + 500.0 )
            #%camera_3d.look_at( _centro_mapa, Vector3.UP )

        "disconnected":
            state_ = "disconnected"

        "viewmodel_click":
            if "event_name" in payload and "owner" in payload:
                if payload[ "event_name" ] == "click":
                    if payload[ "owner" ] == "Azgaard Bridge":
                        if state_ != "browser_connected":
                            control_panel()
        _:
            found = false

    status_updated.emit( state_ )
    return found


func control_panel() -> void:
    OS.shell_open( CONTROL_PANEL )


# generate a random number using the static random generator, and records it 
# in a random number database. If the request at this title is known (there is
# a record in the database ) the number is returned from there instead. 
# 
# This is used because since the app employs multi threads for parallel execution
# of several tasks, it is impossible to call the random number generator in a 
# known and always identical sequence - and that would randomize each run and
# prevent deterministic generation with pseudo random numbers

static var random_db : SQLite = null

static func det_randf( title : String ) -> float:
    if random_db == null:
        random_init()

    random_db.query( """
        SELECT  f 
          FROM  prng 
         WHERE  seed = %d 
           AND  title = '%s'
        """ % [ 
            int( Database.map_seed ), title ])

    var res = random_db.query_result
    if res.size() == 0 or res[ 0 ][ "f" ] == null:
        var f = random.randf()

        random_db.query( """
            INSERT  INTO prng ( seed, title, f )
            VALUES  ( %d, '%s', %f )
            """ % [ 
                int( Database.map_seed ), title, f ])
        return f
    else:
        return res[ 0 ][ "f" ]


static func det_randi_range( title : String, start_ : int, end_ : int ) -> float:
    if random_db == null:
        random_init()

    random_db.query( """
        SELECT  i
          FROM  prng 
         WHERE  seed = %d 
           AND  title = '%s'
        """ % [ 
            int( Database.map_seed ), title ])

    var res = random_db.query_result
    if res.size() == 0 or res[ 0 ][ "i" ] == null:
        var i = random.randi_range( start_, end_ )

        random_db.query( """
            INSERT  INTO prng ( seed, title, i )
            VALUES  ( %d, '%s', %d )
            """ % [ 
                int( Database.map_seed ), title, i ])
        return i
    else:
        return res[ 0 ][ "i" ]


static func random_init() -> void:
    if random_db == null:
        random_db = SQLite.new()
        random_db.path = "user://gaz_prng.db"
        random_db.open_db()

    var create_table := ""

    create_table = """
        CREATE TABLE IF NOT EXISTS prng
        (   id INTEGER PRIMARY KEY AUTOINCREMENT,
            seed INT,
            title TEXT,
            f NUMERIC,
            i INT
        );

        CREATE UNIQUE INDEX IF NOT EXISTS idx_info_unique
        ON prng ( seed, title );
    """
    random_db.query( create_table )

    # TODO: add a 1st insert that will increase an id, and use
    # this id in an update in all accesses to a stored random n,
    # making possible to check if some random numbers are not being
    # used anymore (to be able to clean the DB if needed)

