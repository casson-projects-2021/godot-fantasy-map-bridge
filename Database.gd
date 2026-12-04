class_name Database
extends Node

const debug := false


static var db : SQLite = null
static var burg_info := {}

static var map_seed : int = -1
static var map_seed_id : int = -1

static var walls : WallsManager = null


static func _count_db( table_ : String, filter : String = "" ) -> int :
    if filter.length() > 0 and filter.to_upper().left( 5 ) != "WHERE":
        filter = "AND " + filter
    if filter.length() > 0 and filter.to_upper().left( 5 ) == "WHERE":
        filter = "AND " + filter.substr( 6 )

    db.query( """
        SELECT  COUNT( * ) as qtt
          FROM  %s b
         WHERE  b.burg_seed = %d
           %s

    """ % [ table_, map_seed_id, filter ])

    var res : Array[ Dictionary ] = db.query_result

    if res.size() == 0 or res[ 0 ][ "qtt" ] == null:
        return -1
    else:
        return res[ 0 ][ "qtt" ]


static func _count_vxs( table_ : String, filter : String = "" ) -> int :
    if filter.length() > 0 and filter.to_upper().left( 5 ) != "WHERE":
        filter = "WHERE " + filter

    var _table := table_
    if table_.right( 1 ) == "s":
        _table = _table.left( -1 )

    var sql := """
        SELECT  COUNT( * ) as qtt
          FROM
                {table}_vxs v
         INNER  JOIN
                {table}s b
            ON  v.{table}_id = {seed_id}
         {filter}
    """
    sql = sql.format({ "table": _table, "seed_id": map_seed_id, "filter": filter })
    db.query( sql )

    var res : Array[ Dictionary ] = db.query_result

    if res.size() == 0 or res[ 0 ][ "qtt" ] == null:
        return -1
    else:
        return res[ 0 ][ "qtt" ]


# all records from a table that belong to the current map_seed
static func _delete_db( table_ : String, filter : String = "" ) -> bool :
    if filter.length() > 0 and filter.to_upper().left( 5 ) != "WHERE":
        filter = "AND " + filter
    if filter.length() > 0 and filter.to_upper().left( 5 ) == "WHERE":
        filter = "AND " + filter.substr( 6 )

    return db.query( """
        DELETE  FROM
                %s b
         WHERE  b.burg_seed = %d
           %s

    """ % [ table_, map_seed_id, filter ])


# [ [v3,...], packedv2 ]
static func _get_vxs_v3_pv2_db( table_ : String, filter : String = "" ) -> Array :
    if filter.length() > 0 and filter.to_upper().left( 5 ) != "WHERE":
        filter = "WHERE " + filter

    var _table := table_
    if table_.right( 1 ) == "s":
        _table = _table.left( -1 )

    var sql := """
        SELECT
                x, y, z
          FROM
                {table}_vxs v
         INNER  JOIN
                {table}s b
            ON  v.{table}_id = b.id
           AND  b.burg_seed = {seed_id}
         {filter}
    """
    sql = sql.format({ "table": _table, "seed_id": map_seed_id, "filter": filter })
    db.query( sql )

    var res : Array[ Dictionary ] = db.query_result

    var v3x := []
    var packed = PackedVector2Array()

    if res.size() > 0 and res[ 0 ][ "x" ] != null:
        packed.resize( res.size())

        for i in range( res.size()):
            var vx = res[ i ]
            v3x.append( Vector3( vx.x, vx.y, vx.z ))
                # in watabou data, y (z in godot) is reversed compared with Godot,
                # but the INSERT already reversed the axis
            packed[ i ] = Vector2( vx.x, vx.z )

    return [ v3x, packed ]


static func _get_vxs_center_db( table_ : String, filter : String = "" ) -> Vector3:
    if filter.length() > 0 and filter.to_upper().left( 5 ) != "WHERE":
        filter = "WHERE " + filter

    var regx = RegEx.new()
    regx.compile( r"(?<!\.)\b(id|burg_seed|area|population|notes|tier|rings)\b" )
    filter = regx.sub( filter, "b.$1", true )

    var _table := table_
    if table_.right( 1 ) == "s":
        _table = _table.left( -1 )

    var sql := """
        SELECT
                AVG( x ) as x, AVG( y ) as y, AVG( z ) as z
          FROM
                {table}_vxs v
         INNER  JOIN
                {table}s b
            ON  v.{table}_id = b.id
           and  b.burg_seed = {seed_id}
         {filter}
    """
    sql =  sql.format({ "table": _table, "seed_id": map_seed_id, "filter": filter })
    db.query( sql )

    var res = db.query_result
    if res.size() > 0:
        res = res[ 0 ]
        return Vector3( res[ "x" ], res[ "y" ], res[ "z" ])
    else:
        return Vector3.ZERO


static func _rotate_ring( array_ : Array, shift: int ) -> Array:
    var n: int = array_.size()
    if n <= 1:
        return array_.duplicate()

    var offset: int = posmod( shift, n )
    if offset == 0:
        return array_.duplicate()

    var rotated: Array = array_.slice( offset, n ) + array_.slice( 0, offset )
    return rotated


static func get_geo_id( coord : Array ) -> String :
    var coords = []

    match typeof( coord[ 0 ]):
        TYPE_VECTOR3:
            for v3 in coord:
                coords.append([ v3.x, v3.z ])
        TYPE_VECTOR2:
            for v2 in coord:
                coords.append([ v2.x, v2.y ])
        _:
            coords = coord

    var to_hash = coords.map(
        func( pos: Array ) -> Array: 
            return [ int( round( pos[ 0 ] * 10.0 )), int( round( pos[ 1 ] * 10.0 ) )])
    # dist from origin to rotate de vxs to always start with the same one 
    # even if the data source changes the order
    var dists = to_hash.map(
        func( pos: Array ) -> int: return int( pos[ 0 ] ** 2 + pos[ 1 ] ** 2 ))

    var minpos = dists.find( dists.min())

    to_hash = _rotate_ring( to_hash, minpos )

    var parts:= PackedStringArray()
    for pos in to_hash:
        parts.append( "%d,%d" % pos )

    return ";".join( parts ).sha256_text()


static func _get_burg_info( title : String = "seed" ) -> String:
    if title in burg_info:
        return str( burg_info[ title ])
    else:
        db.query( "SELECT content FROM burg_info WHERE seed = '%s' and title = '%s'" %
                    [ map_seed, title ])
        var res = db.query_result
        if res.size() == 0 or res[ 0 ][ "content" ] == null:
            return ""
        else:
            return res[ 0 ][ "content" ]


static func _get_burg_info_casted( title : String = "seed" ):
    var info : String = _get_burg_info( title )

    if title == "castle_center":
        var castle_center := Vector3()
        castle_center = str_to_var( info.replace( "(", "Vector3(" ))
        return castle_center

    if info.is_valid_int():
        return int( info )

    if info.is_valid_float():
        return float( info )

    return info


static func load( data_tree : Dictionary, modules_ : Dictionary ) -> void:
    db = SQLite.new()
    db.path = "user://gaz_burg.db"
    db.open_db()

    walls = modules_[ "walls" ]
    var local_walls = walls

    var create_table := ""

    for elem in data_tree[ "features" ]:
        if elem.get( "id" )== "azgaar":
            create_table = """
                CREATE TABLE IF NOT EXISTS burg_info
                (   id INTEGER PRIMARY KEY AUTOINCREMENT,
                    seed TEXT,
                    title TEXT,
                    content TEXT
                );

                CREATE UNIQUE INDEX IF NOT EXISTS idx_info_unique
                ON burg_info ( seed, title );
                """
            db.query( create_table )

            # city data
            var url : String = elem.get( "url", "" )
            url = url.substr( url.find( "?" ) + 1 )
            var fields := url.split( "&", false ) # !allow_empty

            for field in fields:
                var kv := field.split( "=", false ) # !allow_empty
                if kv.size() > 1:
                    # burg_info eh montado mesmo q nao se salvem os dados na base,
                    # e vem sempre do JSON
                    burg_info[ kv[ 0 ]] = kv[ 1 ].replace( "%20", " " )
                    # seed needs to be known before add anything with add_info
                    if kv[ 0 ] == "seed":
                        map_seed = int( kv[ 1 ])

            db.query( "BEGIN TRANSACTION" )
            for field in burg_info:
                # add_info nao insere novamente se os dados ja existem, mas faz update
                var last_id := add_info( field, burg_info[ field ])
                if field == "seed":
                    map_seed_id = last_id
            db.query( "COMMIT" )
            break

    # DEBUG: para poder ler a var global estatica como local no debugger
    var _local_burg_info = burg_info

    # values key on GeoJSON are also stored as city data
    for elem in data_tree[ "features" ]:
        if elem.get( "id" )== "values":

            for field in elem:
                if (( "|" + field + "|" ) in "|id|type|generator|version|" ) == false:
                    add_info( field, str( elem[ field ]))
            break

    var can_break : int = [ "buildings", "districts", "roads" ].size()

    for elem in data_tree[ "features" ]:
        if elem.get( "id" ) == "buildings":
            create_table = """
                CREATE TABLE IF NOT EXISTS blocks
                (   id INTEGER PRIMARY KEY AUTOINCREMENT,
                    burg_seed INTEGER,
                    geo_id TEXT,
                    area REAL,
                    population INT,
                    notes TEXT,
                    tier INT,
                    rings INT,
                    FOREIGN KEY( burg_seed ) REFERENCES burg_info( id )
                );--

                CREATE UNIQUE INDEX IF NOT EXISTS idx_blocks_unique
                ON blocks ( burg_seed, geo_id );

                CREATE TABLE IF NOT EXISTS block_vxs
                (   id INTEGER PRIMARY KEY AUTOINCREMENT,
                    block_id INTEGER,
                    x REAL,
                    y REAL,
                    z REAL,
                    FOREIGN KEY( block_id ) REFERENCES blocks( id )
                );
            """
            db.query( create_table )

            create_table = create_table.replace( "block", "house" )
            create_table = create_table.replace( "rings INT,", "rings INT, block_id INT," )

            # houses can be placed outside city blocks - for instance the wall segments and towers
            #create_table = create_table.replace( ");--", "    FOREIGN KEY( block_id ) REFERENCES blocks( id ));" )

            db.query( create_table )

            if "coordinates" in elem:
                var blocks_qtt : int = elem[ "coordinates" ].size()

                var block_id : int = -1
                db.query( "BEGIN TRANSACTION;" )

                # coordinates is an array of arrays, array of rings that define a poly 2d
                    # for block in blocks:
                for i in range( blocks_qtt ):
                    var city_block = elem[ "coordinates" ][ i ]
                    var outer_ring = city_block[ 0 ]

                    if city_block.size() > 1:
                        var file_path = "user://gaz_todo_%s.log" % [ burg_info[ "seed" ]]
                        var file = FileAccess.open( file_path, FileAccess.WRITE )
                        var msg := "block with more than one ring in city with seed: %s"
                        file.store_string( msg % [ burg_info[ "seed" ]])
                        file.close()

                    if outer_ring.is_empty():
                        continue

                    # geo hash to check if the poly is in the database already. We don't insert
                    # again or update if we already have the data, because blocks should never change
                    # (the data is generated by watabou implementation)
                    var geo_id : String = get_geo_id( outer_ring )

                    # verifica poligonos degenerados, concavos ou com auto interseccoes q 
                    # retornam areas anormalm/e altas no shoelace
                    var area : float = GraphUtils.area_2d( outer_ring );
                    var ring : PackedVector2Array = []
                    for coord in outer_ring:
                        ring.append( Vector2( coord[ 0 ], coord[ 1 ]))
                    var hull := Geometry2D.convex_hull( ring )
                    var hull_area_arr : Array[ Vector2 ] = []
                    for v2 : Vector2 in hull:
                        hull_area_arr.append( v2 )
                    var hull_area : float = GraphUtils.area_2d_v2( hull_area_arr );

                    if area > hull_area:
                        area = hull_area
                        print( "encontrada area maior que a do convex hull" )

                    var sql := """
                        INSERT  OR IGNORE INTO blocks 
                                ( burg_seed, geo_id, area, population, notes, tier, rings )
                        VALUES  ( '{seed}', '{geo}', {area}, {pop}, '{notes}', {tier}, {rings} )
                        RETURNING id
                        """
                    sql = sql.format({
                        "seed": map_seed_id,
                        "geo": geo_id,
                        "area": area,
                        "pop": -1,         # populacao é calculada por bloco adiante
                        "notes": '',         # vou usar isso? :D TODO: REFACT: mudar o comentario se for o caso
                        "tier": 0,          # tier 0 = ainda desconhecido
                        "rings": city_block.size()  # deve ser sempre 1, mas caso ocorra, para facilitar o refact
                    })
                    db.query( sql )

                    var res = db.query_result
                    if res.size() > 0 and res[ 0 ][ "id" ] != null:
                        block_id = res[ 0 ][ "id" ]

                        for coord in outer_ring:
                            db.query( """
                                INSERT  INTO block_vxs ( block_id, x, y, z )
                                VALUES  ( %d, %f, %f, %f )
                                """ %
                                [ block_id, coord[ 0 ], 0, -1.0 * coord[ 1 ]])
                                        # y on watabou invertido com relacao ao Godot
                db.query( "COMMIT;" )

            can_break -= 1
            if can_break == 0:
                break

        if elem.get( "id" )== "districts":
            create_table = """
                CREATE TABLE IF NOT EXISTS districts
                (   id INTEGER PRIMARY KEY AUTOINCREMENT,
                    burg_seed INTEGER,
                    geo_id TEXT,
                    name TEXT,
                    tier INT,
                    FOREIGN KEY( burg_seed ) REFERENCES burg_info( id )
                );

                CREATE UNIQUE INDEX IF NOT EXISTS idx_districts_unique
                ON districts ( burg_seed, geo_id );

                CREATE TABLE IF NOT EXISTS district_vxs
                (   id INTEGER PRIMARY KEY AUTOINCREMENT,
                    district_id INTEGER,
                    x REAL,
                    y REAL,
                    z REAL,
                    FOREIGN KEY( district_id ) REFERENCES districts( id )
                );
                """
            db.query( create_table )

            # nao insere novamente se ja vimos os dados
            if "geometries" in elem:
                var districts_qtt : int = elem[ "geometries" ].size()
                var district_id : int = -1

                db.query( "BEGIN TRANSACTION;" )

                for i in range( districts_qtt ):
                    var district = elem[ "geometries" ][ i ]
                    var outer_ring = district[ "coordinates" ][ 0 ]

                    # I believe that there are no districts with holes, so
                    # I don't test and log here
                    if outer_ring.is_empty():
                        continue

                    # geo hash to check if the poly is in the database already. We don't insert
                    # again or update if we already have the data, because districts should never change
                    # (the data is generated by watabou implementation)
                    var geo_id : String = get_geo_id( outer_ring )

                    db.query( """
                        INSERT  OR IGNORE INTO districts 
                                ( burg_seed, geo_id, name, tier )
                        VALUES  ( %d, '%s', '%s', %d )
                        RETURNING id
                        """ %
                        [   map_seed_id,
                            geo_id,
                            district[ "name" ],
                            0       # tier 0 = ainda desconhecido, nao sei se distritos terao tiers, mas
                        ])              # seria boa ideia TODO: REFACT: mudar este comentario se for o caso

                    var res = db.query_result
                    if res.size() > 0 and res[ 0 ][ "id" ] != null:
                        district_id = res[ 0 ][ "id" ]

                        for coord in outer_ring:
                            db.query( """
                                INSERT  INTO district_vxs ( district_id, x, y, z )
                                VALUES  ( %d, %f, %f, %f )
                                """ %
                                [ district_id, coord[ 0 ], 0.0, -1.0 * coord[ 1 ]])
                                        # y on watabou invertido com relacao ao Godot
                db.query( "COMMIT;" )

            can_break -= 1
            if can_break == 0:
                break

        if elem.get( "id" )== "roads":
            create_table = """
                CREATE TABLE IF NOT EXISTS roads
                (   id INTEGER PRIMARY KEY AUTOINCREMENT,
                    burg_seed INTEGER,
                    geo_id TEXT,
                    width REAL,
                    notes TEXT,
                    FOREIGN KEY( burg_seed ) REFERENCES burg_info( id )
                );

                CREATE UNIQUE INDEX IF NOT EXISTS idx_roads_unique
                ON roads ( burg_seed, geo_id );

                CREATE TABLE IF NOT EXISTS road_vxs
                (   id INTEGER PRIMARY KEY AUTOINCREMENT,
                    road_id INTEGER,
                    x REAL,
                    y REAL,
                    z REAL,
                    FOREIGN KEY( road_id ) REFERENCES roads( id )
                );
                """
            db.query( create_table )

            # nao insere novamente se ja vimos os dados
            if "geometries" in elem:
                var roads_qtt : int = elem[ "geometries" ].size()
                var road_id : int = -1
                db.query( "BEGIN TRANSACTION;" )

                for i in range( roads_qtt ):
                    var road = elem[ "geometries" ][ i ]

                    # geo hash to check if the poly is in the database already. We don't insert
                    # again or update if we already have the data, because roads should never change
                    # (the data is generated by watabou implementation)
                    var geo_id : String = get_geo_id( road[ "coordinates" ])

                    var road_data := [
                            #road_id,    # id unico para cada road por burgo
                            map_seed_id,
                            geo_id,
                            float( road[ "width" ]),
                            ''       # nao sei se vou usar, mas pode-se ter tipos diferentes de roads p ex,
                        ]            # seria boa ideia TODO: REFACT: mudar este comentario se for o caso

                    db.query( """
                        INSERT  OR IGNORE INTO roads 
                                ( burg_seed, geo_id, width, notes )
                        VALUES  ( %d, '%s', %f, '%s' )
                        RETURNING id

                        """ % road_data
                    )

                    var res = db.query_result
                    if res.size() > 0 and res[ 0 ][ "id" ] != null:
                        road_id = res[ 0 ][ "id" ]

                        for coord in road[ "coordinates" ]:
                            db.query( """
                                INSERT  INTO road_vxs ( road_id, x, y, z )
                                VALUES  ( %d, %f, %f, %f )
                                """ %
                                [ road_id, coord[ 0 ], 0.0, -1.0 * coord[ 1 ]])
                                        # y on watabou invertido com relacao ao Godot
                db.query( "COMMIT;" )

            can_break -= 1
            if can_break == 0:
                break

    for elem in data_tree[ "features" ]:
        # cadastra como distrito, pq eles definem inner city e periferia e as vezes o castelo
        if elem.get( "id" )== "walls":
            # nao insere novamente se ja vimos os dados, pq roads é um dado q nao muda
            # (vem da implementacao do watabou)
            var tier : int = 6

            if "geometries" in elem:
                var wall_id : int = -1

                for j in range( elem[ "geometries" ].size()):
                    var wall_type := "_other_" + str( j )
                    match j:
                        0:
                            wall_type = "_city"
                            tier = 7
                        1:
                            wall_type = "_castle"
                            tier = 6

                    var wall_ = elem[ "geometries" ][ j ]

                    var geo_id : String = get_geo_id( wall_[ "coordinates" ][ 0 ])

                    var sql_base := """
                        INSERT  OR IGNORE INTO districts 
                                ( burg_seed, geo_id, name, tier )
                        VALUES  ( {seed}, '{geo}', '{name}', {tier} )
                        RETURNING id
                    """
                    var sql : String = sql_base.format({
                        #"id": wall_id,
                        "seed": map_seed_id,
                        "geo": geo_id,
                        "name": wall_type + "_wall_",
                        "tier": tier       # tier will be used to identify the walls
                    })
                    db.query( sql )

                    var res = db.query_result
                    # sometimes districts are identical to the walls,
                    # so the geo_id ends up being the same and the insertion fails
                    if res.size() == 0 or res[ 0 ][ "id" ] == null:
                        var filter : String = "geo_id = '%s'" % geo_id
                        var distr_ = get_lots_query( filter, "districts" ) # table_ = 'districts'

                        if distr_.size() > 0 and distr_[ 0 ][ "id" ] != null:
                            sql = sql_base.format({
                                #"id": wall_id,
                                "seed": map_seed_id,
                                "geo": "#_identical_to_district_#_" + str( distr_[ 0 ][ "id" ]),
                                "name": wall_type + "_wall_",
                                "tier": tier       # tier will be used to identify the walls
                            })
                            db.query( sql )
                            res = db.query_result

                    if res.size() > 0 and res[ 0 ][ "id" ] != null:
                        wall_id = res[ 0 ][ "id" ]

                        for i in range( wall_[ "coordinates" ][ 0 ].size()):
                            var coord = wall_[ "coordinates" ][ 0 ][ i ]
                                            # y no watabou invertido com relacao ao Godot
                            var vx := Vector3( coord[ 0 ], 0.0, -1.0 * coord[ 1 ])
                            db.query( """
                                INSERT  INTO district_vxs ( district_id, x, y, z )
                                VALUES  ( %d, %f, %f, %f )
                                """ %
                                [ wall_id, vx.x, vx.y, vx.z ])

            tier = 6
            if walls.sections.keys().size() == 0:
                for j in range( elem[ "geometries" ].size()):
                    var wall_type := "other_" + str( j )
                    match j:
                        0:
                            wall_type = "city"
                            tier = 7
                        1:
                            wall_type = "castle"
                            tier = 6

                    var vxs_clause = "tier = {tier}".format({ "tier": tier })
                        # [ [v3,...], packedv2 ]
                    var vxs = _get_vxs_v3_pv2_db( "districts", vxs_clause )
                    if vxs[ 0 ].size() == 0:
                        print( "🛑 No vertices in wall " + wall_type )
                        continue

                    walls.sections[ wall_type ] = {
                        "coordinates": vxs[ 0 ], # [ v2, ...]
                        "thickness": float( burg_info[ "wallThickness" ]),
                        "tower_radius": float( burg_info[ "towerRadius" ]),
                        "v2": vxs[ 1 ] # packedV2
                    }

                # verifica se os walls foram fornecidos na ordem correta, externo e castelo
                # (o externo tem q ter area maior - 1o calcula a area neste bloco...)
                for wall_found in walls.sections:
                    var wall_ = walls.sections[ wall_found ]

                    wall_[ "area" ] = GraphUtils.aabb_2d_packed( wall_[ "v2" ]).get_area()

                var walls = walls.sections
                if walls.size() > 1:
                    if walls[ "city" ][ "area" ] < walls[ "castle" ][ "area" ]:
                        print( "swapping walls" )
                        var temp = walls[ "city" ]
                        walls[ "city" ] = walls[ "castle" ]
                        walls[ "castle" ] = temp

                        var update_ = """
                            UPDATE  districts 
                               SET  name = '_temp_'
                             WHERE
                                    burg_seed = '%d'
                               AND  name = '_castle_wall_'

                        """ % map_seed_id

                        db.query( update_ )
                        update_ = update_.replace( "_castle_wall_", "_city_wall_" )
                        update_ = update_.replace( "_temp_", "_castle_wall_" )
                        db.query( update_ )
                        update_ = update_.replace( "_castle_wall_", "_city_wall_" )
                        update_ = update_.replace( "_city_wall_", "_temp_" )
                        db.query( update_ )


static func get_map_center() -> Vector3:
    if db == null:
        push_error( "Database get_map_center called before opening the DB" )
        return Vector3.ZERO

    if "map_center" in burg_info:
        return burg_info[ "map_center" ]

    var query_sql = """
            SELECT
                    content
              FROM  burg_info 
             WHERE
                    seed = '%s' 
               AND  title = 'map_center';

        """ % map_seed

    db.query( query_sql )
    # res = size() == 0 | content: "x: .., y: .., z:.." (String)
    var res = db.query_result

    if res.size() > 0 and res[ 0 ][ "x" ] != null:
        res = res[ 0 ][ "content" ]
        res = res.split( ", ", false ) # !allow_empty
        # res = { x: FLOAT, y: FLOAT, z: FLOAT }
        res = { "x": float( res[ 0 ]), "y": float( res[ 1 ]), "z": float( res[ 2 ])}

    else:
        # map_center never calculated and saved on DB before, calculate. It should
        # be near ( 0, 0 )
        query_sql = """
            SELECT  AVG( x ) as x, AVG( y ) as y, AVG( z ) as z
              FROM
                    blocks d
             INNER  JOIN
                    block_vxs vxs
                ON  vxs.block_id = d.id
               AND  d.burg_seed = %d

        """ % map_seed_id

        db.query( query_sql )
            # res = { x: FLOAT, y: FLOAT, z: FLOAT }
        res = db.query_result[ 0 ]

        query_sql = """
            INSERT  OR IGNORE INTO
                    burg_info
                    ( seed, title, content )
            VALUES
                    ( '%s', 'map_center', '%s' )
        """ % [
                burg_info[ "seed" ], 
                str( res[ "x" ]) + ", " + str( res[ "y" ]) + ", " + str( res[ "z" ])
        ]
        db.query( query_sql )

    burg_info[ "map_center" ] = Vector3( res[ "x" ], res[ "y" ], res[ "z" ])
    return burg_info[ "map_center" ]


# earth_coords esta apenas desenhando um octagono de 3Km de raio em vez de pegar o 
# earth do GeoJSON
static func earth_coords() -> Array:
    var center := get_map_center()

    var vxs : Array[ Vector3 ] = []

    # gera octogono de 3K de raio
    var side := 1.0 / ( 1.0 + sqrt( 2.0 ))
    
    var octagon : Array[ Vector2 ] = [ 
        Vector2( -1, side ), Vector2( -side, 1 ), Vector2( side, 1 ), 
        Vector2( 1, side ), Vector2( 1, -side ), Vector2( side, -1 ), 
        Vector2( -side, -1 ), Vector2( -1, -side )
    ]
    for rel_vx in octagon:
        vxs.append( Vector3( center.x + 3000.0 * rel_vx.x, center.y, center.z + 3000.0 * rel_vx.y ))

    var indices: PackedInt32Array = [ 3, 0, 1, 1, 2, 3, 6, 3, 4, 4, 5, 6, 3, 6, 7, 3, 7, 0 ]
    #Geometry2D.triangulate_polygon( vxs )

    # testar a normal para fazer o reverse se for o caso
    # verifica se as normais tem um componente do UP
    var test_n = []
    for i in range( 3 ):
        test_n.append( Vector3( vxs[ indices[ i ]].x, 0.0, vxs[ indices[ i ]].z ))

    # Calcula a normal da face usando o produto vetorial (Cross Product)
    var edge1 = test_n[ 1 ] - test_n[ 0 ]
    var edge2 = test_n[ 2 ] - test_n[ 0 ]
    var face_normal = edge1.cross( edge2 ).normalized()

    if face_normal.y > 0:
        # TODO: usar a funcao do Godot is_clockwise
        print( "normais invertidas" )
        for i in range( 0, indices.size(), 3 ):
            var temp = indices[ i + 1 ]
            indices[ i + 1 ] = indices[ i + 2 ]
            indices[ i + 2 ] = temp

    return [ vxs, indices ]


static func get_roads() -> Array[ Dictionary ]:
    if db == null:
        push_error( "Database get_roads called before opening the DB" )
        return []

    var query_sql = """
        SELECT
                r.id as road_id,
                r.width,
                x, y, z
          FROM  roads r
         INNER  JOIN
                road_vxs vxs
            ON  vxs.road_id = r.id
           AND  r.burg_seed = %d
         ORDER  BY
                r.id,
                vxs.id

    """ % map_seed_id

    db.query( query_sql )
    var roads_sql = db.query_result
    var roads : Array[ Dictionary ] = []

    var road_id : int = -1
    for vx in roads_sql:
        if vx[ "road_id" ] != road_id:
            var coord_array : Array[ Vector3 ] = [ Vector3 ( vx[ "x" ], vx[ "y" ], vx[ "z" ]), ]

            if roads.size() > 0:
                roads[ -1 ][ "v2" ] = PackedVector2Array( 
                    roads[ -1 ][ "coordinates" ].map( 
                        func( item ): return Vector2( item.x, item.z )))

            var new_road := {
                "id":     vx[ "road_id" ],
                "width":  vx[ "width" ],
                "coordinates": coord_array
            }
            road_id = vx[ "road_id" ]
            roads.append( new_road )
        else:
            roads[ -1 ][ "coordinates" ].append( Vector3 ( vx[ "x" ], vx[ "y" ], vx[ "z" ]))

    if roads.size() > 0:
        if !( "v2" in roads[ -1 ]):
            roads[ -1 ][ "v2" ] = PackedVector2Array( 
                roads[ -1 ][ "coordinates" ].map( 
                    func( item ): return Vector2( item.x, item.z )))

    return roads


# [{ "id": block_id, "area": ..., "tier": ..., "coordinates": [ Vector3 ]}, ... ]
static func get_lots( table_ : String = "blocks" ) -> Array[ Dictionary ] :
    if db == null:
        push_error( "Database get_lots called before opening the DB" )
        return [] as Array[ Dictionary ]

    var _table := table_
    var type := table_.left( -1 )

    if table_.right( 1 ) != "s":
        type = table_
        _table += "s"

    var query_sql = """
        SELECT
                b.id,
                b.area, b.tier,
                x, y, z
          FROM  {table} b
         INNER  JOIN
                {type}_vxs vxs
            ON  vxs.{type}_id = b.id
           AND  b.burg_seed = {seed}
         ORDER  BY
                b.id,
                vxs.id
    """
    query_sql = query_sql.format({ "table": _table, "type": type, "seed": map_seed_id })

    db.query( query_sql )
    var res = db.query_result
    var blocks : Array[ Dictionary ] = []

    var block_id : int = -1
    for vx in res:
        if vx[ "id" ] != block_id:
            var coord_array : Array[ Vector3 ] = [ Vector3 ( vx[ "x" ], vx[ "y" ], vx[ "z" ]), ]
            var new_block := {
                "id": vx[ "id" ], "area": vx[ "area" ],
                "coordinates": coord_array, "tier": vx[ "tier" ]
            }
            block_id = vx[ "id" ]
            blocks.append( new_block )
        else:
            blocks[ -1 ][ "coordinates" ].append( Vector3 ( vx[ "x" ], vx[ "y" ], vx[ "z" ]))

    # [{ "id": block_id, "coordinates": [ Vector3 ]}, ... ]
    return blocks


static func get_block_query( sql_filter : String ) -> Dictionary :
    if db == null:
        push_error( "Database get_block_query called before opening the DB" )
        return {}

    sql_filter += " LIMIT 1"

    var res = get_lots_query( sql_filter ) # table_ = 'blocks'
    if res.size() == 0:
        return {}
    else:
        return res[ 0 ]


static func get_house_query( sql_filter : String ) -> Dictionary :
    if db == null:
        push_error( "Database get_house_query called before opening the DB" )
        return {}

    sql_filter += " LIMIT 1"

    var res = get_lots_query( sql_filter, "houses" ) # table_ = 'houses'
    if res.size() == 0:
        return {}
    else:
        return res[ 0 ]


# [{ "id": block_id, "coordinates": [ Vector3 ], <"area": ...>, <"tier": ...> }] <> if blocks or houses
static func get_lots_query( sql_filter : String, table_ : String = "blocks" ) -> Array[ Dictionary ]:
    if db == null:
        push_error( "Database get_lots_quert called before opening the DB" )
        return []

    sql_filter = sql_filter.strip_edges().strip_escapes() + "\n"
    if sql_filter.left( 5 ).to_lower() != "order":
        if sql_filter.left( 5 ).to_lower() != "where":
            sql_filter = "AND " + sql_filter
        if sql_filter.left( 5 ).to_lower() == "where":
            sql_filter = "AND " + sql_filter.substr( 6 )

    var type : String = table_
    var _table : String = table_

    if type.right( 1 ) == "s":
        type = type.left( -1 )
    else:
        _table += "s"

    var regx = RegEx.new()
    regx.compile( r"(?<!\.)\b(id|burg_seed|area|population|notes|tier|rings|name|title|content|block_id|width)\b" )
    sql_filter = regx.sub( sql_filter, "b.$1", true )

    var area_field : String = ""

    if _table == "blocks" or _table == "houses":
        area_field = """, b.area, b.tier
            """

    var query_sql = """
        SELECT
                b.id as {type}_id
                {area}
          FROM  {table} b
         WHERE
                b.burg_seed = {seed}
         {filter}
    """
    query_sql = query_sql.format({
        "seed": map_seed_id,
        "type": type,
        "table": _table,
        "filter": sql_filter,
        "area": area_field
    })

    db.query( query_sql )
    var blocks_sql = db.query_result
    var blocks_res : Array[ Dictionary ] = []

    if blocks_sql.size() == 0:
        print( "🛑 get_lots_query returned zero lots. Resulting query: ", sql_filter )
        return []

    for j in range( blocks_sql.size()):
        var curr_block := {}

        query_sql = """
            SELECT  x, y, z
              FROM
                    {type}_vxs vxs
             WHERE
                    vxs.{type}_id = {lot_id}
             ORDER  BY
                    vxs.id
        """

        query_sql = query_sql.format({ "type": type, "lot_id": blocks_sql[ j ][ type + "_id" ]})

        db.query( query_sql )
        var vxs = db.query_result

        for i in range( vxs.size()):
            var vx = vxs[ i ]
            if i == 0:
                var coord_array : Array[ Vector3 ] = [ Vector3 ( vx[ "x" ], vx[ "y" ], vx[ "z" ]), ]
                curr_block = {
                    "id": blocks_sql[ j ][ type + "_id" ],
                    "coordinates": coord_array
                }
                if "area" in  blocks_sql[ j ]:
                    curr_block[ "area" ] = blocks_sql[ j ][ "area" ]
                if "tier" in  blocks_sql[ j ]:
                    curr_block[ "tier" ] = blocks_sql[ j ][ "tier" ]
            else:
                curr_block[ "coordinates" ].append( Vector3 ( vx[ "x" ], vx[ "y" ], vx[ "z" ]))
        blocks_res.append( curr_block )

    # { "id": block_id, "coordinates": [ Vector3 ]}
    return blocks_res


static func run( sql_query : String ) -> Array[ Dictionary ]:
    if not db.query( sql_query ):
        print( "🛑 Query Error: ", db.error_message )
    return db.query_result


static func add_info( title : String, content : String ) -> int:
    if db == null:
        push_error( "Database add_info called before opening the DB" )
        return -1

    db.query( "SELECT * FROM burg_info WHERE seed = '%s' and title = '%s'" % [ 
        map_seed, title ])

    var res = db.query_result

    if res.size() == 0 or res[ 0 ][ "title" ] == null:
        db.query( """
            INSERT  INTO burg_info ( seed, title, content )
            VALUES  ( '%s', '%s', '%s' )
            RETURNING id

            """ % 
            [ map_seed, title, content ])

        res = db.query_result

    else:
        db.query( """
            UPDATE  burg_info 
               SET  content = '%s'
             WHERE  seed = '%s'
               AND  title = '%s'

            """ % 
            [ content, map_seed, title ])

    burg_info[ title ] = content

    return res[ 0 ][ "id" ]



# updates the house and the block with the informed tier, tier 3 as default is for masters and
# rich merchants
static func copy_block_as_house( block_id : int, tier : int = 3, notes : String = "" ) -> int:
    var house_exists := """
        SELECT  id
          FROM  houses
         WHERE  block_id = %d
    """ % block_id

    db.query( house_exists )
    var res = db.query_result

    if res.size() > 0 and res[ 0 ][ "id" ] != null:
        return -1

    var query_sql = """
            INSERT  INTO
                    houses
                    ( burg_seed, geo_id, area, population, notes, tier, rings, block_id )
            SELECT
                    burg_seed, geo_id, area, population, '{notes}',
                    {tier},
                    rings, id /* block_id */
              FROM  blocks
             WHERE  id = {block_id}
            RETURNING id
        """
    var data = { "notes": notes, "tier": tier, "block_id": block_id }
    query_sql = query_sql.format( data )
    db.query( query_sql )
    res = db.query_result

    var house_id = res[ 0 ][ "id" ]

    query_sql = """
            UPDATE  blocks
               SET  tier = {tier}
             WHERE  id = {block_id}

        """
    query_sql = query_sql.format( data )
    db.query( query_sql )

    query_sql = """
            INSERT  INTO
                    house_vxs ( house_id, x, y, z )
            SELECT
                    {house_id},
                    x, y, z
              FROM  block_vxs
             WHERE  block_id = {block_id}
             ORDER  BY
                    id;
    """
    query_sql = query_sql.format({ "block_id": block_id, "house_id": house_id })
    db.query( query_sql )

    return house_id


static func get_house_db_by_geoid( geo_id : String ) -> Dictionary:
    var house_exists := """
        SELECT  *
          FROM  houses
         WHERE  geo_id = '%s'
    """ % geo_id

    db.query( house_exists )
    var res = db.query_result

    if res.size() == 0 or res[ 0 ][ "id" ] == null:
        return {}
    else:
        return res[ 0 ]


static func add_house( block_id: int, house_data : Dictionary ) -> int:
    var geo_id : String = get_geo_id( house_data[ "coordinates" ])

    var house_exists := """
        SELECT  id
          FROM  houses
         WHERE  geo_id = '%s'
    """ % geo_id

    db.query( house_exists )
    var res = db.query_result

    if res.size() > 0 and res[ 0 ][ "id" ] != null:
        return -1

    var query_sql = """
            INSERT  INTO
                    houses
                    ( burg_seed, geo_id, area, population, notes, tier, rings, block_id )
            VALUES  
                    (   {seed}, '{geo}', {area}, {population}, '{notes}',
                        {tier}, 1, {block_id}
                    )
            RETURNING id
        """
    var data := { "seed": map_seed_id }
    data.merge( house_data )

    data[ "geo" ] = geo_id
    if typeof( data[ "coordinates" ][ 0 ]) == TYPE_VECTOR2:
        data[ "area" ] = GraphUtils.area_2d_v2( data[ "coordinates" ])
    if typeof( data[ "coordinates" ][ 0 ]) == TYPE_VECTOR3:
        data[ "area" ] = GraphUtils.area_2d_v2( data[ "coordinates" ].map(
            func( v3 ) -> Vector2: return Vector2( v3.x, v3.z )))

    data[ "rings" ] = 1
    data[ "block_id" ] = block_id

    if !( "population" in data ):
        data[ "population" ] = -1

    if !( "notes" in data ):
        data[ "notes" ] = ""

    if !( "tier" in data ):
        data[ "tier" ] = 0

    query_sql = query_sql.format( data )
    db.query( query_sql )

    res = db.query_result
    var house_id : int = res[ 0 ][ "id" ]

    db.query( "BEGIN TRANSACTION" )
    for vx in data[ "coordinates" ]:
        var x := 0.0; var z := 0.0

        if typeof( vx ) == TYPE_VECTOR2:
            x = vx.x; z = vx.y
        if typeof( vx ) == TYPE_VECTOR3:
            x = vx.x; z = vx.z
        if typeof( vx ) != TYPE_VECTOR2 and typeof( vx ) != TYPE_VECTOR3:
            x = vx[ 0 ]; z = vx[ 1 ]

        query_sql = """
            INSERT  INTO
                    house_vxs ( house_id, x, y, z )
            VALUES
                    (   {house_id},
                        {x}, {y}, {z}
                    )
        """
        query_sql = query_sql.format({ "house_id": house_id, "x": x, "y": 0.0, "z": z })
        db.query( query_sql )

    db.query( "COMMIT" )

    return house_id


# [{ id: castle_id(house), "block_id": castle_id(block), num_vxs: vcs_qtty }]
    # saves burg info 'castle center' if we never searched for the castle before
    # copy_block_as_house is called and updates the house and the block with tier 5
static func get_castle() -> Array[ Dictionary ]:
    if db == null:
        push_error( "Database get_castle called before opening the DB" )
        return []

    # check if there is a castle saved as a building, and use it
    # if there is one. Otherwise find the castle in the map.
    var query_sql = """
        SELECT
                h.id,
                h.block_id,
                COUNT( * ) as num_vxs
          FROM  houses h
         INNER  JOIN
                house_vxs vxs
            ON  vxs.house_id = h.id
           AND  tier = 5
           AND  h.burg_seed = %d
         GROUP  BY
                h.id

    """ % map_seed_id

    db.query( query_sql )
    var castle = db.query_result

    if castle.size() > 0 and castle[ 0 ][ "id" ] != null:
        # if there is castles as buildings (this function have already runned for this
        # city in the past) a castle center should have been calculated as well
            # the burg info castle center must exists and we are not checking it here
        return castle

    # if we are here, we never searched the map for the castle before - find the castle

    # if there is a castle district, the info is trusted
    # ( no need to check if it is inside city walls )
    query_sql = """
        SELECT
                d.id as district_id,
                x, y, z
          FROM  districts d
         INNER  JOIN
                district_vxs vxs
            ON  vxs.district_id = d.id
           AND  d.burg_seed = {map_seed_id}
                                                /* select district [Cc]astle if exists */
           AND  (    name = ( SELECT name FROM districts 
                               WHERE burg_seed = {map_seed_id} AND name LIKE '_astle' )

                                            /* or, if castle does not exist, the district _castle_wall_ */
                  OR name = ( SELECT name FROM districts 
                               WHERE burg_seed = {map_seed_id} AND name LIKE '!_castle!_wall!_' ESCAPE '!' 
                                 AND NOT EXISTS
                                     (  SELECT name FROM districts 
                                        WHERE burg_seed = {map_seed_id} AND name LIKE '_astle' )
                               LIMIT 1
                            )
                )
         ORDER  BY
                d.id,
                vxs.id
    """

    query_sql = query_sql.format({ "map_seed_id": map_seed_id })
    db.query( query_sql )
    castle = db.query_result

    # no district to indicate where the castle is
    var candidates : Array [ Dictionary ] = []

    if castle.size() == 0 or castle[ 0 ][ "district_id" ] == null:
        var msg : String = "w/o castle, assuming building with max area ";
        if walls.sections.size() > 0:
            msg += "inside the city walls "
        print( msg )

        # A castle will always exists as a concept: it may be just the central building
        # of city's administration. If there is no official "castle" district, first
        # search for a building inside a castle wall, and if there is no castle wall, it
        # will be the building with most area

        candidates = Database.get_lots_query( "ORDER BY area DESC" ) # table_ = 'blocks'
        if candidates.size() == 0:
            # should be impossible: there are no blocks
            print( "🛑 error: get_castle with no buildings (empty city?)" )
            return []
        else:
            for testing in candidates:
                var outside := false
                if "castle" in walls.sections:
                    # if the exec pointer never enter this if, the first (biggest area) is selected
                    for coord in testing[ "coordinates" ]:
                        var test_vx = Vector2( coord.x, coord.z )
                        if !Geometry2D.is_point_in_polygon( test_vx, walls.sections[ "castle" ][ "v2" ]):
                            outside = true
                            break
                if outside == false:
                    # set the block and the house with the tier
                    var last_id = copy_block_as_house( testing[ "id" ], 5 ) # tier 5: castle
                    add_info( "castle_center", str( _get_vxs_center_db( "blocks", "id = %d" % testing[ "id" ])))

                    return [{ "id": last_id, "block_id": testing[ "id" ], "num_vxs": testing[ "coordinates" ].size()}]

            # should be impossible: the castle district or wall is 
            # outside the city without any buildings inside
            print( "🛑 error: get_castle, castle wall/district do not enclose the castle" )
            return []

    # if we reach this point in the method, there is a castle district

    # find the building(s) in the district: the ones with 
    # all the vertices inside the district's poly
    candidates = Database.get_lots_query( "ORDER BY area DESC" ) # table_ = 'blocks'
    var castle_district := PackedVector2Array()
    castle_district.resize( castle.size())
    for i in range( castle.size()):
        castle_district[ i ] = Vector2( castle[ i ][ "x" ], castle[ i ][ "z" ])
    var res : Array[ Dictionary ] = []

    # just one castle should exists, but if more than one results, all buildings
    # will be part of the castle complex
    var max_area : float = 0

    for testing in candidates:
        var outside := false
        for coord in testing[ "coordinates" ]:
            var test_vx = Vector2( coord.x, coord.z )
            if !Geometry2D.is_point_in_polygon( test_vx, castle_district ):
                outside = true
                break
        if outside == false:
            var last_id = copy_block_as_house( testing[ "id" ], 5 ) # tier 5: castle
            if testing[ "area" ] > max_area:
                max_area = testing[ "area" ]
                add_info( "castle_center", str( _get_vxs_center_db( "blocks", "id = %d" % testing[ "id" ])))

            res.append({ "id": last_id, "block_id": testing[ "id" ], "num_vxs": testing[ "coordinates" ].size() })

    # should be impossible: no building inside the district
    if res.size() == 0:
        print( "🛑 error: get_castle, district does not enclose the castle" )

    # [{ id_do_castelo: num_de_vcs }]
    return res
