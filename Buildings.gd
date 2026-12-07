class_name BuildingsManager
extends Node

const App := preload( "res://Main.gd" )

var root_scene = null
var manager : MainLoopManager = null
var modules_ := {}

var noble_houses : Array[ Dictionary ] = []

const save_stats := true
var file = null
var castle_block : Array[ Dictionary ] = []

# TODO: REFACT: obsoleto, remover apos remover a removed_from_generate_buildings
var buildings_data := { "o": {}, "named": {}}

var walls : Array[ Vector3 ] = []

var master_blocks : Array[ Dictionary ] = []
var master_blocks_keys := []

var minuto_blocks : Array[ Dictionary ] = []
var minuto_blocks_keys := []

var poor_blocks : Array[ Dictionary ] = []
var poor_blocks_keys := []


var burg_name : String = "unknown"

var total_area : float = -1.0

func _ready() -> void:
    pass


func _subdiv_block( block : Dictionary ) -> Array[ Dictionary ]:
    #   1 -------- 2      1--------2       1----m1---2
    #   |          |      |        |       |    ]    |
    #   |          |  ~>  m1=======m2  or  |    ]    |
    #   |          |      |        |       |    ]    |
    #   0----------3      0--------3       0----m2---3

    var house1 := { "coordinates": []}
    var house2 := { "coordinates": []}

    # if the block is not a triangle, we can choose the 1st or 2nd edge,
    # otherwise we choose the 1st edge only
    var cut_edge_1 = 0
    var coords = block[ "coordinates" ]
    if coords.size() > 3:
            # det_randf records the random number 1st used
            # to keep generation deterministic
        var geo_id = Database.get_geo_id( block[ "coordinates" ])
        if App.det_randf( geo_id ) > 0.5:  # prgn title = geo_id (unique for a set o vxs)
            cut_edge_1 = 1

    house1[ "coordinates" ].append( coords[ 0 ])
    if cut_edge_1 > 0:
        house1[ "coordinates" ].append( coords[ 1 ])

    # mid point in the selected edge
    var mid1 = ( coords[ 1 + cut_edge_1 ] + coords[ cut_edge_1 ]) / 2
    house2[ "coordinates" ].append( mid1 )

    # if we selected the 1st edge, add from mid until the end, except 
    # the last point. If we selected the 2nd, we add the last point
    for i in range( 1 + cut_edge_1, coords.size() - ( 1 - cut_edge_1 ), 1 ):
        house2[ "coordinates" ].append( coords[ i ])

    # mid point of the last edge if we selected the 2nd edge, or
    # the one before the last if we selected the 1st
    var mid2 = ( coords[ 0 - ( 1 - cut_edge_1 )] + coords[ -1 -( 1 - cut_edge_1 )]) / 2

    # close 2nd subdiv
    house2[ "coordinates" ].append( mid2 )

    # add the two midpoints (the cutting edge) in the 1st subdiv
    house1[ "coordinates" ].append( mid1 )
    house1[ "coordinates" ].append( mid2 )

    # if we choose the first edge, add the last pt to 1st subdiv
    if cut_edge_1 == 0:
        house1[ "coordinates" ].append( coords[ -1 ])

    house1[ "area" ] = GraphUtils.area_2d_v2( house1[ "coordinates" ].map(
        func( v3 ) -> Vector2: return Vector2( v3.x, v3.z )))
    house2[ "area" ] = GraphUtils.area_2d_v2( house2[ "coordinates" ].map(
        func( v3 ) -> Vector2: return Vector2( v3.x, v3.z )))

    return [ house1, house2 ]


#  Algorhytm to create houses on city blocks
# 
#  1 - calculate how to rotate the poly using Ritter approximation: choose any vx
#       (v0) and find the vx with the biggest distance to it (Va). Then find the Vx 
#       (Vb) most distant to Va, and use Vb - Va as a local H axis (rotate the poly
#       by minus this angle )
#  2 - calculate bbox, and its area
#  3 - calculate shoelace area for the poly, consider the smaller of the two (shoelace
#       can produce a bigger area in degenerated cases, so if it happens,
#       it is a sign that the poly is not convex or have some problem, like
#       duplicated vxs or colinear edges)
#  4 - calculate the isoperimetric ratio: 4 * PI *A / perimeter^2 
#  5 - discard, using the isoperimetric approximation, irregular cases (too thin to be
#       useful) - generate a public space in this area (garden, corral, etc)
#  6 - project the vertices on the bbox using the angle to the putative center. That will
#       form new edges in bbox space. If any edge runs against the winwding order that 
#       is a sign that the poly is not convex and works as a simplified convex
#       hull algorithm (however it is not garanteed to work)
#  7 - use the algorithm of partitioning with restrictions, in paralel waves of execution,
#       starting with nobles, then going through masters, middle class, poor.
#       Partitioning should slice the poly by slicing the bbox in pieces proportional to 
#       the areas for each tier.
#  8 - discard if any of the parts is irregular after partitioning


func generate_buildings( modules_param : Dictionary ) -> void:
    modules_ = modules_param
    castle_block = get_castle()

    generate_nobles()


# [{ id: castle_id(house), block_id: castle_id(block), num_vxs: vcs_qtty }]
    # saves burg info 'castle center' if we never searched for the castle before
    # copy_block_as_house is called and updates the house and the block with tier 5
func get_castle() -> Array[ Dictionary ]:
    var db : SQLite = Database.db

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

    """ % Database.map_seed_id

    var castle = Database.run( query_sql )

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

    query_sql = query_sql.format({ "map_seed_id": Database.map_seed_id })
    castle = Database.run( query_sql )

    # no district to indicate where the castle is
    var candidates : Array [ Dictionary ] = []

    if castle.size() == 0 or castle[ 0 ][ "district_id" ] == null:
        var msg : String = "w/o castle, assuming building with max area ";
        if modules_[ "walls" ].sections.size() > 0:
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
                if "castle" in modules_[ "walls" ].sections:
                    # if the exec pointer never enter this if, the first (biggest area) is selected
                    for coord in testing[ "coordinates" ]:
                        var test_vx = Vector2( coord.x, coord.z )
                        if !Geometry2D.is_point_in_polygon( test_vx, modules_[ "walls" ].sections[ "castle" ][ "v2" ]):
                            outside = true
                            break
                if outside == false:
                    # set the block and the house with the tier
                    var last_id = house_from_block( testing[ "id" ], 5 ) # tier 5: castle
                    Database.add_info( 
                        "castle_center", 
                        str( Database._get_vxs_center_db( "blocks", "id = %d" % testing[ "id" ])))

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
            var last_id = house_from_block( testing[ "id" ], 5 ) # tier 5: castle
            if testing[ "area" ] > max_area:
                max_area = testing[ "area" ]
                Database.add_info(
                    "castle_center",
                    str( Database._get_vxs_center_db( "blocks", "id = %d" % testing[ "id" ])))

            res.append({ "id": last_id, "block_id": testing[ "id" ], "num_vxs": testing[ "coordinates" ].size() })

    # should be impossible: no building inside the district
    if res.size() == 0:
        print( "🛑 error: get_castle, district does not enclose the castle" )

    # [{ id_do_castelo: num_de_vcs }]
    return res


func generate_nobles():
    var population : int = int( Database.burg_info[ "population" ])
    # deterministic, we can calculate every time even with data in the DB
    var nobles_qtt : int = int( float( population ) * 0.03 )
    burg_name = Database.burg_info[ "name" ]

    print( "no burgo ", burg_name, " temos ", nobles_qtt, " nobres" )
    Database.add_info( "nobles", str( nobles_qtt ))
        # min, max # of houses
    var min_nobles_per_house : int = 15
    var max_nobles_per_house : int = 40
    var noble_houses_range := [ 
        int( clamp( ceili( float( nobles_qtt ) / float( max_nobles_per_house )), 1, nobles_qtt )),
        int( clamp( ceili( float( nobles_qtt ) / float( min_nobles_per_house )), 1, nobles_qtt ))]

    # quantity of nobles' houses
    var noble_houses_qtt := int( noble_houses_range[ 0 ])

    var diff : int = noble_houses_range[ 1 ] - noble_houses_range[ 0 ]
    noble_houses_range[ 1 ] = noble_houses_range[ 0 ] + diff / 2

    if noble_houses_range[ 1 ] > noble_houses_range[ 0 ]:
        # num of houses for nobles in this burg.
        # det_randi_range stores the random number to be deterministic
        noble_houses_range.append( 
            App.det_randi_range( "noble_houses_range", noble_houses_range[ 0 ], noble_houses_range[ 1 ]))
                # noble_houses_range = [ min, max, random_value_in_between ]
        noble_houses_qtt = noble_houses_range[ 2 ]

    print( "no burgo ", burg_name, " temos ", noble_houses_qtt, " casas de nobres" )
    Database.add_info( "noble houses", str( noble_houses_qtt ))

    var nobles_per_house := []

    # if we have the info in the DB we don't need to generate again
    # check if we have the info in the database and avoid calculate again in this case.
        # Here we look for records of city blocks updated to reflect that the entire block is
        # a noble house (tier 4)
    noble_houses = Database.run( """
        SELECT  id as block_id,
                area
          FROM
                blocks
         WHERE
                burg_seed = %d
           AND  tier = 4

        """ % Database.map_seed_id
    )

    if noble_houses.size() > 0 and noble_houses[ 0 ][ "block_id" ] != null:
        nobles_per_house = str_to_var( Database._get_burg_info( "nobles per house" ))
        print( "no burgo ", burg_name, ", nobres por casas: ", nobles_per_house, " (from db)" )
        castle_3d()
        nobles_3d()

    nobles_per_house.resize( noble_houses_qtt )
    nobles_per_house.fill( min_nobles_per_house )

    diff = nobles_qtt - min_nobles_per_house * noble_houses_qtt

    var count = 0;

    # to save just one instead of 10K random numbers in the DB
    var start_prng = App.det_randi_range( "start nobles per house dist", 0, noble_houses_qtt - 1 )
    var local_rnd = RandomNumberGenerator.new()
    local_rnd.seed = App.random.seed + start_prng

    while diff > 0 and count < 10000:
        var house_num : int = local_rnd.randi_range( 0, noble_houses_qtt - 1 )
        if nobles_per_house[ house_num ] < max_nobles_per_house:
            nobles_per_house[ house_num ] += 1
            diff -= 1
        count += 1

    print( "no burgo ", burg_name, ", nobres por casas: ", nobles_per_house )
    Database.add_info( "nobles per house", str( nobles_per_house ))

    var _local_burg_info_debug = Database.burg_info
                                                    # initialized in get_castle
    var castle_center : Vector3 = Database._get_burg_info_casted( "castle_center" )

    var sql := _get_dist_sql()

    var noble_houses_id_list = []
    var noble_id_list_s := ""

    # no blocks marked as noble houses: we never determined
    # which blocks would contain noble houses in the past for this burg
    var noble_sql = sql.format({
        "cx": castle_center.x,
        "cy": 0.0,
        "cz": castle_center.z,
        "map_seed_id": Database.map_seed_id,
        "limit": noble_houses_qtt
    });

    # search for blocks with 200m2+, exclude the castle (that must be determined before,
    # so get_castle must be called before this fn), and sort using manhattan distance to
    # the castle. We limit to the number of noble houses that we already know that exists
    # in the burg (and can recover less than this number if there are not enough blocks 
    # with 200m2+)
    noble_houses = Database.run( noble_sql )

    # if there are not enough blocks, remove the area restriction - we will have in this
    # burg nobles with less money, or that culturally use less space
    if noble_houses.size() < noble_houses_qtt:
        noble_sql = noble_sql.replace( "AND  b.area >= 200", "AND  b.area >= 80 " )
        noble_sql = noble_sql.replace( "LIMIT  " + str( noble_houses_qtt ),
            "LIMIT  " + str( noble_houses_qtt - noble_houses.size()))

        var small_nobles := Database.run( noble_sql )
        noble_houses.append_array( small_nobles )

    # TODO: se nao se achar mais casas de nobres, estamos num vilarejo e ai a quantidade de
    # nobres tem q ser reduzida
    if noble_houses.size() < noble_houses_qtt:
        print( "nao eh possivel alocar ", noble_houses_qtt, " casas de nobres" )

    noble_houses_id_list = noble_houses.map( func( house ) -> int : return house[ "block_id" ])
    noble_id_list_s = str( noble_houses_id_list ).replace( "[", "" ).replace( "]", "" )

    # update the DB, marking all the blocks with tier 4 (nobles). Noble houses will always
    # use all the block, even if it is huge.
    Database.run( """
        UPDATE  blocks
            SET  tier = 4
            WHERE  burg_seed = %d
            AND  id in (%s)

        """ % [ Database.map_seed_id, noble_id_list_s ])

    # create the houses at the city blocks in the DB
    houses_from_blocks( "tier = 4" )

    castle_3d()
    nobles_3d()


func nobles_3d() -> void:
    pass


# add the meshes for the castle
func castle_3d() -> void:
    var nobles = modules_[ "nobles" ]

    var vxs_clause = "tier = 5"
        # [ [v3,...], packedv2 ]
    var vxs = Database._get_vxs_v3_pv2_db( "houses", vxs_clause ) 

    var castle_2d : PackedVector2Array = vxs[ 1 ] # [ v3x, packed2 ]
    print( "castle_2d ", castle_2d )

    var height_ = min( 9.0, 3.0 + ceili( GraphUtils.area_packed_v2( castle_2d ) ** ( 1.0 / 3.0 )))
    var masonry = generate_masonry( castle_2d )

    var xform := Transform3D( Basis.IDENTITY, Vector3( 0.0, -0.1, 0.0 ))

    var castle_texture = "res://resources/textures/castle_sandstone/large_sandstone_blocks_"

    GraphUtils.add_extrudes( nobles, castle_texture, masonry, height_, xform )

    # { "masonry": [{ "walls": [ packedv2, ...], "height": f },]}
    var chambers = generate_chambers( castle_2d, height_ )

    for chamber in chambers[ "masonry" ]:
        GraphUtils.add_extrudes(
            nobles, castle_texture, chamber[ "walls" ], chamber[ "height"], xform )


# chambers will generate internal walls to create a space that could be the internal
# patio, a patio with a keep, just a keep,or nothing (nothing will mean a closed
# building, so in this case a ceiling will close the entire space
    # returns { "masonry": [{ "walls": [ packedv2, ...], "height": f },]}
func generate_chambers( building_2d : PackedVector2Array, height_ : float, width : float = 10.0 
) -> Dictionary:

    var corridors_ = []
    var building := building_2d.duplicate()
    var cut_tgt := building_2d.duplicate()

    # we will use percentage of the area to decide the castle blueprint
    var total_area = GraphUtils.area_packed_v2( building )
    var last_area := 0.0

    # each edge generates a corridor
    var vxs_qtt = building.size()
    for i in vxs_qtt:
        var vx = building[ i ]
        var nxt = building[( i + 1 ) % vxs_qtt ]

        var dir = ( nxt - vx ).normalized()
            # normal vector
        var n = Vector2( -dir.y, dir.x ) * width
        var corridor_cut = PackedVector2Array([ 
            vx - n - dir * width,
            nxt - n + dir * width,
            nxt + n + dir * width,
            vx + n  - dir * width 
        ])

        # cut more than the width from the bulk (2 times the width)
        var pieces = Geometry2D.clip_polygons( cut_tgt, corridor_cut )
        var poly_info = GraphUtils.poly_with_max_area( pieces )
        if poly_info.size() > 0:
            cut_tgt = poly_info[ 0 ] # [ poly, idx in array, area ]
            last_area = poly_info[ 2 ]
        else:
            last_area = 0.0
            break

    # check the remaining area. If there is nothing left, or it is too small,
    # the building have no internal open space, and no keep (at least not one
    # taller than the rest of the castle)
    if last_area < 100.0:
        return { "masonry": [{ "walls": [], "height": height_ },]}

    # if the internal space have at least 400m2 still left, but less than 10%,
    # that space will be a keep, and the castle will not have an internal patio
    if last_area >= 400.0 and ( last_area / total_area ) <= 0.1:
        var ratio_ = 2.0 + App.det_randf( "keep height increase - no courtard" )
        return { "masonry": [{   "walls": generate_masonry( cut_tgt ), 
                                "height": height_ * ratio_ },]}

    # if the internal space have more than 50% the total area, we may
    # try again extending the walls
    if ( last_area / total_area ) >= 0.5:
        var no_courtyard := true; var count := 0; var increase := 0.6
        while no_courtyard and count < 3:
            var attempt = generate_chambers( building_2d, height_, width * ( 1.0 + increase ))
            # if when we try to increase the space for the rooms and that 
            # eliminate de keep, we reduce the increase and try again
            if attempt[ "masonry" ].size() >= 2:
                break
            increase /= 2.0
            count += 1

    # if we have another case ( > 10%, < 60% ) we add a keep somewhere
    # in the castle and generate the inner walls of the courtyard anyway
        # first, create the keep tower(s) slicing the shape of the 
    # internal courtyard
    var keep = cut_tgt.duplicate()
    # get aabb
    var keep_aabb = GraphUtils.aabb_2d_packed( keep )
    # get a random slice of it
    var slice_num : int  = App.det_randi_range( "keep geom generation slice", 0, 3 )
    var rect_size := Vector2( keep_aabb.size.x / 4.0, keep_aabb.size.y )
    var newpos : Vector2 = keep_aabb.position + Vector2( keep_aabb.size.x / 4.0 * slice_num, 0 )
    var slice = Rect2( newpos, rect_size )
    var slice_poly = GraphUtils.rect2_to_poly( slice )

    # rotate the slice to follow the castle rotation
    var castle_axis = ritter_axis( building )
    var a = atan2( castle_axis.y, castle_axis.x )
    slice_poly = rotate_points( slice_poly, a - 0.785398, ctr )   # 0.785398 = PI / 4. = 45o

    
    keep = Geometry2D.intersect_polygons( keep, slice_poly )

    # if there are no results, there is no keep
    if keep.size() == 0:
        return { "masonry": [{ "walls": generate_masonry( cut_tgt ), "height": height_ },]}

    # if anything end up being too narrow or too small, expand it
    var per_r := 0.0
    for i in keep.size():
        var tower : PackedVector2Array = keep[ i ]
        per_r = GraphUtils.isoperimetric_packed( tower )
                            # calculated by isoperimetric_packed
        if GraphUtils.last_area < 400.0 or per_r < 0.5: # one side 4x the other or more
            # use AABB-45 Ritter inflation technique to expand (my invention :D - I think)
            keep[ i ] = GraphUtils.oblique_hull_expansion( tower, GraphUtils.last_area )

    # now we anchor the towers in the outer walls. For each we find an anchor point
    # in the outside edges using edge-traversal technique: we traverse P{ref} as a
    # distance over the external perimeter P. P{ref} will be the perimeter of the 
    # internal patio, adding the perimeter of each tower.
        # find the internal patio putative center
    var mini = GraphUtils.shrink_poly_packed_v2( cut_tgt, 10 )
    var ctr = GraphUtils.aabb_2d_packed( mini ).get_center()

    var p_base := GraphUtils.perimeter_packed( cut_tgt )
    var ext_p := GraphUtils.perimeter_packed( building )

    while p_base > ext_p:
        p_base -= ext_p

    var res = { "masonry": [{ "walls": generate_masonry( cut_tgt ), "height": height_ }]}
    var ratio_ = 2.0 + App.det_randf( "keep height increase - with courtard" )
    height_ *= ratio_

    for i in keep.size():
        var tower : PackedVector2Array = keep[ i ]
        p_base += GraphUtils.perimeter_packed( tower )

        while p_base > ext_p:
            p_base -= ext_p

        # traverse the external edges the calculated distance so far
        var so_far := 0.0; var anchor := Vector2.ZERO; var found := false

        for j in building.size():
            var vx = building[ j ]
            var nxt = building[( j + 1 ) % vxs_qtt ]
            var edge = nxt - vx
            var len_ := edge.length()
            so_far += len_
                # anchor point found
            if so_far > p_base:
                so_far = p_base - ( so_far - len_ )
                var r := so_far / len_
                anchor = vx + edge.normalized() * r
                found = true
                break
        if !found:
            anchor = building[ -1 ]

        # move th tower to the final location
        var vec_ref : Vector2 = anchor - ctr
        # start aligning bboxes
        var aabb_ = GraphUtils.aabb_2d_packed( building )
        keep_aabb = GraphUtils.aabb_2d_packed( tower )
        var move_ : Vector2 = aabb_.position - keep_aabb.position
        for j in tower.size():
            tower[ j ] += move_

        # calculate the vector from the tower putative center to the anchor
        var mini_tower = GraphUtils.shrink_poly_packed_v2( tower, 10 )
        var tower_ctr = GraphUtils.aabb_2d_packed( mini_tower ).get_center()

        # move again
        var vec_2 = anchor - tower_ctr
        vec_ref = vec_ref + vec_2

        for j in tower.size():
            tower[ j ] += vec_ref

        # last step is to get towards the bbox (the side that is closest)
        keep_aabb = GraphUtils.aabb_2d_packed( tower )
        var tl = aabb_.position - keep_aabb.position
        var br = aabb_.end - keep_aabb.end
        var l := int( tl.x ); var t := int( tl.y ); var r_ := int( br.x ); var b := int( br.y )
        var abs_diffs = [ absi( l ), absi( t ), absi( r_ ), absi( b )]
        var idx := abs_diffs.find( abs_diffs.min())

        var final_ := Vector2.ZERO
        match idx:
            0: final_.x = l
            1: final_.y = t
            2: final_.x = r_
            _: final_.y = b

        for j in tower.size():
            tower[ j ] += final_

        res[ "masonry" ].append({ "walls": generate_masonry( tower ), "height": height_ })

    return res


# returns [ packedv2, ...]
func generate_masonry( building_2d : PackedVector2Array, width : float = 3.0 ) -> Array:
    var walls_ = []
    var building := building_2d.duplicate()

    # each edge generates a masonry wall
    var vxs_qtt = building.size()
    for i in vxs_qtt:
        var vx = building[ i ]
        var nxt = building[( i + 1 ) % vxs_qtt ]

        var dir = ( nxt - vx ).normalized()
            # normal vector
        var n = Vector2( -dir.y, dir.x ) * width
        var wall_cut = PackedVector2Array([ vx - n, nxt - n, nxt + n, vx + n ])

        # cut more than the wall from the bulk (2 times the width)
        var pieces = Geometry2D.clip_polygons( building, wall_cut )
        var poly_info = GraphUtils.poly_with_max_area( pieces )

        # if the building is tiny it may disappear
        if poly_info.size() > 0:
            wall_cut = poly_info[ 0 ] # [ poly, idx in array, area ]

            # cut the resulting poly from the complete castle to generate an internal wall
            pieces = Geometry2D.clip_polygons( building, wall_cut )
            poly_info = GraphUtils.poly_with_max_area( pieces )

            if poly_info.size() > 0:
                walls_.append( poly_info[ 0 ])

    return walls_


# copy blocks into houses (houses that fill the entire block). Different from house_from_block,
# this one copy the tier from the blocks, so it must be set first
func houses_from_blocks( filter : String ) -> bool:
    # detect id in the filter and change to block_id to check if the houses already exist
    var regx = RegEx.new()
    regx.compile( r"(?<!\.)\bid\b" )
    var sql_filter : String = regx.sub( filter, "block_id", true )

    var house_exists := """
        SELECT  id
          FROM  houses
         WHERE  %s
           AND  burg_seed = %d

    """ % [ sql_filter, Database.map_seed_id ]

    var res = Database.run( house_exists )

    if res.size() > 0 and res[ 0 ][ "id" ] != null:
        return false

    var query_sql = """
            INSERT  INTO
                    houses
                    ( burg_seed, geo_id, area, population, notes, tier, rings, block_id )
            SELECT
                    burg_seed, geo_id, area, population, notes, tier,
                    rings, id /* block_id */
              FROM  blocks
             WHERE  %s

        """ % filter

    res = Database.run( query_sql )

    query_sql = """
            INSERT  INTO
                    house_vxs ( house_id, x, y, z )
            SELECT
                    h.id, vxs.x, vxs.y, vxs.z
              FROM  block_vxs vxs
             INNER  JOIN
                    blocks b
                ON  vxs.block_id = b.id
               AND  b.burg_seed = {seed}
             INNER  JOIN
                    houses h
                ON  h.block_id = b.id
             WHERE  {filter}
             ORDER  BY
                    h.id, vxs.id;
    """
    query_sql = query_sql.format({ "seed": Database.map_seed_id, "filter": filter })
    Database.run( query_sql )

    res = Database.run( "SELECT changes() AS affected_rows" )

    if res.size() > 0 and res[ 0 ][ "affected_rows" ] != null:
        return res[ 0 ][ "affected_rows" ] > 0
    else:
        return false


# creates the house and updates the house and the block with the informed tier, tier 3 
# as default is for masters and rich merchants
func house_from_block( block_id : int, tier : int = 3, notes : String = "" ) -> int:
    var house_exists := """
        SELECT  id
          FROM  houses
         WHERE  block_id = %d
           AND  burg_seed = %d

    """ % [ block_id, Database.map_seed_id ]

    var res = Database.run( house_exists )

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
    res = Database.run( query_sql )

    var house_id = res[ 0 ][ "id" ]

    query_sql = """
            UPDATE  blocks
               SET  tier = {tier}
             WHERE  id = {block_id}

        """
    query_sql = query_sql.format( data )
    Database.run( query_sql )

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
    Database.run( query_sql )

    return house_id


func generate_buildings_old() -> void:
    # global master_blocks, master_blocks_keys, total_area

    var start_usec := Time.get_ticks_usec()

    # if it was not yet, the house for the castle is generated and the
    # tier is set for the house and the block that contains the castle
    castle_block = Database.get_castle()
    print( "get castle: ", ( Time.get_ticks_usec() - start_usec ))
    start_usec = Time.get_ticks_usec()
    print( "a print" )
    var after_ = Time.get_ticks_usec()
    print( "two prints took: ", ( Time.get_ticks_usec() - start_usec ),
            " and one ", ( Time.get_ticks_usec() - after_ ))

        # calculate master_blocks, total_area
    start_usec = Time.get_ticks_usec()
    burg_pre_process()
    after_ = Time.get_ticks_usec()
    print( "burg_pre_process took: ", ( after_ - start_usec ) / 1000 )

    # check if we have to run to determine the masters and rich merchants houses - if we 
    # executed in the past and they are already in the DB, we skip it

    # we keep a fix ratio, 12% of population for masters and rich merchants (see 
    # comment in burg_pre_process) and 20% of total city area
    var population : int = int( Database.burg_info[ "population" ])
    #var masters : int = int( float( population ) * 0.12 )
    var area_masters := total_area * .2

    var exists_ = Database.run( """
        SELECT sum( area ) as a FROM houses WHERE burg_seed = %d and tier = 3""" % Database.map_seed_id )

    if exists_[ 0 ][ "a" ] != null:
        area_masters -= exists_[ 0 ][ "a" ]

    # masters and rich merchants houses can't exceed 150m2, so the blocks have to be
    # subdivided if they are bigger. burg_pre_process returned all the remaining candidate 
    # blocks, ordered by distance from the castle.
                    # [{ block_id: ..., area: ..., castle_dist: ... }, ...]
    master_blocks_keys = []; var blocks_ = []; var blocks : Dictionary = {}
    var max_id := -1
    if area_masters > 0:
        master_blocks_keys = master_blocks.map( func( item ) -> int: return item[ "block_id" ])

        # [{ "id": block_id, "coordinates": [ Vector3 ], <"area": ...>, <"tier": ...> }] <> if blocks or houses
            # get the vxs (and tier 0 below is 'unprocessed')
        blocks_ = Database.get_lots_query( "tier = 0" )   # table_ = "blocks"

        # to traverse in the order indicated by master_blocks
        for block_ in blocks_:
            blocks[ block_[ "id" ]] = block_
            if max_id < block_[ "id" ]:
                max_id = block_[ "id" ]

    # blocks can be added to the list while this loop runs. Added blocks will be 
    # the ones that even after subdiv are still too big and have to be divided again
    var pos : int = -1
    while true:
        if area_masters < 0:  # finished generating master houses
            break

        pos += 1
        if pos >= master_blocks.size():
            break

        # blocks that are in the house list but not in the query: already have a tier
        if master_blocks[ pos ][ "block_id" ] not in blocks:
            continue

        var block = blocks[ master_blocks[ pos ][ "block_id" ]]

        if block[ "id" ] in master_blocks_keys:
            # check if the area is under 150. If it is, we have the simplest case, 
            # the house is the entire block
            if block[ "area" ] <= 150:
                var house_name := "master house " + str( block[ "id" ])
                    # tier 3, masters and rich merchants (popolo grasso)
                Database.copy_block_as_house( block[ "id" ], 3, house_name )
                Database.run( "UPDATE blocks SET tier = 3 WHERE burg_seed = %d AND id = %d " % [
                            Database.map_seed_id, block[ "id" ]])
                area_masters -= block[ "area" ]

            # the block have more than 150m2, subdivide it
            else:
                var subdiv = _subdiv_block( block )
                var house1 : Dictionary = subdiv[ 0 ]
                var house2 : Dictionary = subdiv[ 1 ]

                # if any of the areas is below 25m2, the subdiv failed to produce a house
                # with an acceptable size. This block is then bigger than 150, but 
                # cannot be used as a master house - it is a public, special building.
                # We use 42m2 here because we are including a 0.75m margin around the
                # house for alleys
                if house1[ "area" ] < 42.0 or house2[ "area" ] < 42.0:
                    # update tier to 8 (special, public building)
                    Database.run( "UPDATE blocks SET tier = 8 WHERE burg_seed = %d AND  id = %d " % [
                            Database.map_seed_id, block[ "id" ]])
                    var temple := { "coordinates": block[ "coordinates"], "tier": 8,
                        "notes": "public %d" % block[ "id" ]
                    }
                    var _id := Database.add_house( block[ "id" ], temple )
                    continue

                # * if any of the areas is between 40 and 80, we have a middle class
                #    house. We may have 2 middle class houses, or 1 middle class and one master.
                # * The same for an area below 40 (but in this case it is a
                #    poor house and a master house - an employee that lives near the masters)
                # * Add them using the correct tier (so we may start the poor / middle
                #    class generation ahead of time here)
                # * finally any area that remains above 150 after the subdiv adds a 
                #    new block to be further subdivided
                var max_tier = -1
                for i in range( 2 ):
                    var curr_house = house1 if i == 0 else house2

                    var tier := -1
                    var notes := "master %d-%d"
                        # 150m2, using 196 to include margin of 0.75m for alleys
                    if curr_house[ "area" ] <= 196 and curr_house[ "area" ] > 80:
                        tier = 3; notes = "master %d-%d";

                        # 80m2, including margin of 0.75m for alleys
                    if curr_house[ "area" ] <= 110: # middle class (popolo minuto)
                        tier = 2; notes = "minuto %d-%d";

                        # 40m2, including margin of 0.75m for alleys
                    if curr_house[ "area" ] <= 64: # poor
                        tier = 1; notes = "poor %d-%d";

                    if tier == -1:
                        # here a block with the same id as the one just seen is added. We need to
                        # create a copy on blocks too or that will have no effect
                        master_blocks.insert( pos + 1, master_blocks[ pos ].duplicate( true )) # duplicate deep
                        master_blocks[ pos + 1 ][ "area" ] = curr_house[ "area" ]

                        max_id += 1
                        blocks[ max_id ] = block.duplicate( true )
                        blocks[ max_id ][ "coordinates" ] = curr_house[ "coordinates" ].duplicate()
                        blocks[ max_id ][ "area" ] = curr_house[ "area" ]

                        master_blocks[ pos + 1 ][ "block_id" ] = max_id
                        continue

                    if max_tier < tier:
                        max_tier = tier

                    var house_data := { "coordinates": curr_house[ "coordinates"], "tier": tier,
                        "notes": notes % [ i, block[ "id" ]]
                    }
                    var _id := Database.add_house( block[ "id" ], house_data )

                    if tier == 3:
                        area_masters -= curr_house[ "area" ]
                    continue

                if max_tier > 0:
                    Database.run( 
                        "UPDATE  blocks SET tier = %d WHERE burg_seed = %d AND id = %d " % [
                        max_tier, Database.map_seed_id, block[ "id" ]])

    master_blocks.clear()
    master_blocks_keys.clear()

    burg_process_2()

    # we keep a fix ratio, 50% of population for middle class ( popolo minuto - see 
        # comment in burg_pre_process) and 46% of total city area
    #var minuto : int = int( float( population ) * 0.50 )
    var area_minuto := total_area * .39

    exists_ = Database.run( """
        SELECT sum( area ) as a FROM houses WHERE burg_seed = %d and tier = 2""" % Database.map_seed_id )

    if exists_[ 0 ][ "a" ] != null:
        area_minuto -= exists_[ 0 ][ "a" ]

    # middle class houses can't exceed 80m2, so the blocks have to be
    # subdivided if they are bigger. burg_process_2 returned all the remaining candidate 
    # blocks, ordered by distance from the castle.
                    # [{ block_id: ..., area: ..., castle_dist: ... }, ...]
    minuto_blocks_keys = []; blocks_ = []; blocks = {}
    if area_minuto > 0:
        minuto_blocks_keys = minuto_blocks.map( func( item ) -> int: return item[ "block_id" ])

        # [{ "id": block_id, "coordinates": [ Vector3 ], <"area": ...>, <"tier": ...> }] <> if blocks or houses
            # get the vxs (and tier 0 below is 'unprocessed')
        blocks_ = Database.get_lots_query( "tier = 0" )   # table_ = "blocks"

        # to traverse in the order indicated by minuto_blocks
        max_id = -1
        for block_ in blocks_:
            blocks[ block_[ "id" ]] = block_
            if max_id < block_[ "id" ]:
                max_id = block_[ "id" ]

    # blocks can be added to the list while this loop runs. Added blocks will be 
    # the ones that even after subdiv are still too big and have to be divided again
    pos = -1
    while true:
        if area_minuto < 0:  # finished generating middle class houses
            break

        pos += 1
        if pos >= minuto_blocks.size():
            break

        # blocks that are in the house list but not in the query: already have a tier
        if minuto_blocks[ pos ][ "block_id" ] not in blocks:
            continue

        var block = blocks[ minuto_blocks[ pos ][ "block_id" ]]

        if block[ "id" ] in minuto_blocks_keys:
            # check if the area is under 80. If it is, we have the simplest case, 
            # the house is the entire block
            if block[ "area" ] <= 80:
                var house_name := "minuto house " + str( block[ "id" ])
                    # tier 2, middle class (popolo minuto)
                Database.copy_block_as_house( block[ "id" ], 2, house_name )
                Database.run( "UPDATE blocks SET tier = 2 WHERE burg_seed = %d AND id = %d " % [
                            Database.map_seed_id, block[ "id" ]])
                area_minuto -= block[ "area" ]

            # the block have more than 80m2, subdivide it
            else:
                var subdiv = _subdiv_block( block )
                var house1 : Dictionary = subdiv[ 0 ]
                var house2 : Dictionary = subdiv[ 1 ]

                # if any of the areas is below 25, the subdiv failed to produce a house
                # with an acceptable size. This block is then bigger than 80, but 
                # cannot be used as a middle class house - it is a tier 3 building
                        # 25m2, including margin of 0.75m for alleys
                if house1[ "area" ] < 42.0 or house2[ "area" ] < 42.0:
                    # update tier to 3 (master house)
                    Database.run( "UPDATE blocks SET tier = 3 WHERE burg_seed = %d AND  id = %d " % [
                            Database.map_seed_id, block[ "id" ]])
                    var master_h := { "coordinates": block[ "coordinates"], "tier": 3,
                        "notes": "master %d" % block[ "id" ]
                    }
                    var _id := Database.add_house( block[ "id" ], master_h )
                    continue

                # * if any of the areas is between 40 and 80, we have a middle class
                #    house. We may have 2 middle class houses, 1 middle class and one poor
                #    or two poor houses, or any combo with one middle and one poor and a 
                #    block larger than a middle class house
                # * Add them using the correct tier (so we may start the poor 
                #    generation ahead of time here)
                # * finally any area that remains above 80 after the subdiv adds a 
                #    new block to be further subdivided
                var max_tier = -1
                for i in range( 2 ):
                    var curr_house = house1 if i == 0 else house2

                    var tier := -1
                    var notes := "minuto %d-%d"

                        # 80m2, including margin of 0.75m for alleys
                    if curr_house[ "area" ] <= 110: # middle class
                        tier = 2;

                        # 40m2, including margin of 0.75m for alleys
                    if curr_house[ "area" ] <= 64: # poor
                        tier = 1; notes = "poor %d-%d";

                    if tier == -1:
                        # here a block with the same id as the one just seen is added. We need to
                        # create a copy on blocks too or that will have no effect
                        minuto_blocks.insert( pos + 1, minuto_blocks[ pos ].duplicate( true )) # duplicate deep
                        minuto_blocks[ pos + 1 ][ "area" ] = curr_house[ "area" ]

                        max_id += 1
                        blocks[ max_id ] = block.duplicate( true )
                        blocks[ max_id ][ "coordinates" ] = curr_house[ "coordinates" ].duplicate()
                        blocks[ max_id ][ "area" ] = curr_house[ "area" ]

                        minuto_blocks[ pos + 1 ][ "block_id" ] = max_id
                        continue

                    if max_tier < tier:
                        max_tier = tier

                    var house_data := { "coordinates": curr_house[ "coordinates"], "tier": tier,
                        "notes": notes % [ i, block[ "id" ]]
                    }
                    var _id := Database.add_house( block[ "id" ], house_data )

                    if tier == 2:
                        area_minuto -= curr_house[ "area" ]

                if max_tier > 0:
                    Database.run( 
                        "UPDATE  blocks SET tier = %d WHERE burg_seed = %d AND id = %d " % [
                        max_tier, Database.map_seed_id, block[ "id" ]])

    minuto_blocks.clear()
    minuto_blocks_keys.clear()

    # finally, all the remaining houses will be poor houses
    burg_process_3()

    # we keep a fix ratio, 35% of population for the poor class (see 
    # comment in burg_pre_process) and 30% of total city area. But we do not
        # use it here because all the remaining houses must be poor houses
    #var poor : int = int( float( population ) * 0.35 )

    # poor houses can't exceed 40m2 and cannot be smaller than 25m2, so the blocks have to be
    # subdivided if they are bigger. burg_process_3 returned all the remaining 
    # blocks, and all have to be used to create poor houses or middle class houses at most
    blocks_ = []; blocks = {}
                    # [{ block_id: ..., area: ..., castle_dist: ... }, ...]
    poor_blocks_keys = poor_blocks.map( func( item ) -> int: return item[ "block_id" ])

    # [{ "id": block_id, "coordinates": [ Vector3 ], <"area": ...>, <"tier": ...> }] <> if blocks or houses
        # get the vxs (and tier 0 below is 'unprocessed')
    blocks_ = Database.get_lots_query( "tier = 0" )   # table_ = "blocks"

    # to traverse in the order indicated by minuto_blocks
    max_id = -1
    for block_ in blocks_:
        blocks[ block_[ "id" ]] = block_
        if max_id < block_[ "id" ]:
            max_id = block_[ "id" ]

    # blocks can be added to the list while this loop runs. Added blocks will be 
    # the ones that even after subdiv are still too big and have to be divided again
    pos = -1
    while true:
        pos += 1
        if pos >= poor_blocks.size():
            break

        # blocks that are in the house list but not in the query: already have a tier
        if poor_blocks[ pos ][ "block_id" ] not in blocks:
            continue

        var block = blocks[ poor_blocks[ pos ][ "block_id" ]]

        if block[ "id" ] in poor_blocks_keys:
            # check if the area is under 40. If it is, we have the simplest case, 
            # the house is the entire block
                # 40m2, including margin of 0.75m for alleys
            if block[ "area" ] <= 64:
                var house_name := "poor " + str( block[ "id" ])
                    # tier 1, poor class
                Database.copy_block_as_house( block[ "id" ], 1, house_name )
                Database.run( "UPDATE blocks SET tier = 1 WHERE burg_seed = %d AND id = %d " % [
                            Database.map_seed_id, block[ "id" ]])

            # the block have more than 40m2, subdivide it
            else:
                var subdiv = _subdiv_block( block )
                var house1 : Dictionary = subdiv[ 0 ]
                var house2 : Dictionary = subdiv[ 1 ]

                # if any of the areas is below 25, the subdiv failed to produce a house
                # with an acceptable size. This block is then bigger than 40, but 
                # cannot be used as a poor class house - it is a tier 8 building,
                # a special one, public or a temple, in a poor area
                    # 25m2, including margin of 0.75m for alleys
                if house1[ "area" ] < 42.0 or house2[ "area" ] < 42.0:
                    # a poor tenement
                    Database.run( "UPDATE blocks SET tier = 1 WHERE burg_seed = %d AND  id = %d " % [
                            Database.map_seed_id, block[ "id" ]])
                    var middle_h := { "coordinates": block[ "coordinates"], "tier": 1,
                        "notes": "public %d" % block[ "id" ]
                    }
                    var _id := Database.add_house( block[ "id" ], middle_h )
                    continue

                # * if any of the areas is between 25 and 40, we have a poor class
                #    house. We may have only poor class houses, so houses bigger than
                #    40m2 will be a poor tenement
                # * Add them using the correct tier 
                # * finally any area that remains above 40 after the subdiv adds a 
                #    new block to be further subdivided
                for i in range( 2 ):
                    var curr_house = house1 if i == 0 else house2

                    var tier := -1
                    var notes := "poor %d-%d"

                        # 40m2, including margin of 0.75m for alleys
                    if curr_house[ "area" ] <= 64: # poor class
                        tier = 1;

                    if tier == -1:
                        # here a block with the same id as the one just seen is added. We need to
                        # create a copy on blocks too or that will have no effect
                        poor_blocks.insert( pos + 1, poor_blocks[ pos ].duplicate( true )) # duplicate deep
                        poor_blocks[ pos + 1 ][ "area" ] = curr_house[ "area" ]

                        max_id += 1
                        blocks[ max_id ] = block.duplicate( true )
                        blocks[ max_id ][ "coordinates" ] = curr_house[ "coordinates" ].duplicate()
                        blocks[ max_id ][ "area" ] = curr_house[ "area" ]

                        poor_blocks[ pos + 1 ][ "block_id" ] = max_id
                        continue

                    var house_data := { "coordinates": curr_house[ "coordinates"], "tier": tier,
                        "notes": notes % [ i, block[ "id" ]]
                    }
                    var _id := Database.add_house( block[ "id" ], house_data )

                Database.run( 
                    "UPDATE  blocks SET tier = %d WHERE burg_seed = %d AND id = %d " % [
                    1, Database.map_seed_id, block[ "id" ]])


# removed because get_castle already copy the castle blocks as buildings
func removed_from_generate_buildings() -> void:
    var blocks = []             # added to avoid errors
    var castle_block_id := -1   # added to avoid errors

    var o := "o"             # added to avoid syntax errors
    var named := "named"     # added to avoid syntax errors

    for block in blocks:
        var block_id : int = block[ "id" ]

        if block_id == castle_block_id:
                # building id = block_id * 1000 + building num inside the block (seq)
            buildings_data[ o ][ block_id * 1000 ] = { 
                "block_id": block_id, "tier": 5,       # tier 5 for the castle only
                "coordinates": block[ "coordinates" ],  # the castle is the entire city block
                "seq": 0, "area": block[ "area" ]
            }
            buildings_data[ named ][ "castle" ] = block_id * 1000
            buildings_data[ named ][ block_id * 1000 ] = "castle"

    # find centroid, not averave of vertices, removed. get_castle uses get_vxs_center_db, 
    # that just calculate average of vertices. For distance from the castle algorithms, that 
    # is enough

    # The analysis is performed by burg_pre_process, but we find the castle center here
    var castle = buildings_data[ o ][ buildings_data[ named ][ "castle" ]]
    var castle_aabb := GraphUtils.aabb_2d_xz_v3( castle[ "coordinates" ])
    var castle_aabb_area := castle_aabb.get_area()

    var castle_mini := GraphUtils.shrink_poly_2d_xz_v3( castle[ "coordinates" ], 2 ) # iteractions = 2
    var mini_aabb := GraphUtils.aabb_v2( castle_mini )
    var mini_area := mini_aabb.get_area()
    var area_lim := float( max( castle_aabb_area / 100.0, 2.0 ))

    while mini_area > area_lim:
        castle_mini = GraphUtils.shrink_poly_v2( castle_mini, 2 ) # iteractions = 2
        mini_aabb = GraphUtils.aabb_v2( castle_mini )
        mini_area = mini_aabb.get_area()

    var castle_center := mini_aabb.get_center()
    buildings_data[ o ][ buildings_data[ named ][ "castle" ]][ "center" ] = castle_center


func draw_simple_buildings( roads : RoadsManager = null ) -> void:
    print( "Buildings Manager: drawing simple buildings" )

#     # check if some of the towers are overlapping roads - a sign that they are
#     # gate towers, not simple round ones. This is another spatial qyery in SQL.
#     # We recover the data but confirm it only when drawing, because the Geometry
#     # of the towers is created only when drawing them
#     var overlap_sql = """
        # WITH towers AS
        # (   SELECT  h.id as h_id, vxs.house_id, x as tx, z as tz,
        #             vxs.id as h_vx_id,
        #             COALESCE( CAST( content as NUMERIC ), 8.0 ) as tower_r
        #         FROM
        #             houses h
        #         INNER  JOIN
        #             house_vxs vxs
        #         ON  vxs.house_id = h.id
        #         AND  h.burg_seed = {seed}
        #         AND  notes LIKE '% tower %'
        #         LEFT  JOIN
        #             burg_info i
        #         ON  i.seed = ( SELECT content FROM burg_info WHERE id = {seed})
        #         AND  title = 'towerRadius'
        # ),
        # vxs AS
        # (   SELECT  r.id as r_id, vxs.road_id, x, z,
        #             vxs.id as r_vx_id, 
        #             LEAD( vxs.x ) OVER (PARTITION BY vxs.road_id ORDER BY vxs.id ) as nxt_x,
        #             LEAD( vxs.z ) OVER (PARTITION BY vxs.road_id ORDER BY vxs.id ) as nxt_z
        #         FROM
        #             roads r
        #         INNER  JOIN
        #             road_vxs vxs
        #         ON  vxs.road_id = r.id
        #         AND  r.burg_seed = {seed}
        # ),
        # overlap AS
        # (   SELECT  h_id as tower_id, road_id, r_vx_id, x, z, nxt_x, nxt_z,
        #             ABS( nxt_x - x ) / 2 as manh_r_x,
        #             ABS( nxt_z - z ) / 2 as manh_r_z,
        #             ABS((( x + nxt_x ) / 2 ) - tx ) as manh_d_x, 
        #             ABS((( z + nxt_z ) / 2 ) - tz ) as manh_d_z
        #         FROM  vxs
        #         CROSS  JOIN
        #             towers
        #         WHERE
        #             nxt_x IS NOT NULL
        #         AND  ( manh_d_x - manh_r_x - tower_r ) < 0
        #         AND  ( manh_d_z - manh_r_z - tower_r ) < 0
        # )
        # SELECT  DISTINCT  tower_id, road_id FROM overlap ORDER BY tower_id, road_id
#     """
# 
#     overlap_sql = overlap_sql.format({ "seed": Database.map_seed_id  })
#     var tower_overlap : Array[ Dictionary ] = Database.run( overlap_sql )

    var buildings : Array[ Dictionary ] = Database.get_lots( 'houses' )
    for building in buildings:
        draw_simple_building( building, buildings, roads ) #, tower_overlap )


func draw_simple_building( 
        building: Dictionary,
        buildings: Array[ Dictionary ],
        roads : RoadsManager = null
# ,
#         tower_overlap : Array[ Dictionary ] = []
    ) -> void:

    var building_coords = building[ "coordinates" ]

#     var towers_overlapping : Array = tower_overlap.map( 
#         func( item : Dictionary ) -> int: return item[ "tower_id" ])

    var roads_ids := [] # towers may overlap roads

#     if towers_overlapping.size() > 0:
#         roads_ids = roads.data.map( func( item : Dictionary ) -> int : return item[ "id" ])

    var tier : int = building.get( "tier", 1 )

    if !root_scene:
        var tree = Engine.get_main_loop() as SceneTree
        root_scene = tree.current_scene

    var building_2d : PackedVector2Array = []
    if tier < 6:
        # houses, above 5 we have towers and wall segments
        for pt in building_coords:
            building_2d.append( Vector2( pt.x, pt.z ))
#     else:
#         # tower, otherwise it is a section of the wall with 4 vcs
#         if building_coords.size() == 1:
#             var radius := float( Database.burg_info.get( "towerRadius", 8.0 ))
#             var pt = building_coords[ 0 ]
#             building_2d.resize( 36 )
#             for i in range( 36 ):
#                 building_2d[ i ] = Vector2( pt.x + radius * cos( deg_to_rad( float( i ) * 10.0 )),
#                                              pt.z + radius * sin( deg_to_rad( float( i ) * 10.0 )))
# 
#             # check if the tower is overlapping roads - a sign that they are
#             # gate towers, not simple round ones. This is another spatial qyery in SQL.
# 
#             # since we use bound boxes on the query, we have to confirm intersection with a
#             # more precise method
#             if tower_overlap:
#                 if building[ "id" ] in towers_overlapping:
#                     var overlap = tower_overlap[ towers_overlapping.find( building[ "id" ])]
#                     var road = roads.data[ roads_ids.find( overlap[ "road_id" ])]
# 
#                     var intersects := false
#                     for vx in road[ "v2" ]:
#                         if Geometry2D.is_point_in_polygon( vx, building_2d ):
#                             intersects = true
#                             break
#                     if !intersects:
#                         var piece : Array[ PackedVector2Array ] = []
#                         piece = Geometry2D.intersect_polyline_with_polygon( road[ "v2" ], building_2d )
#                         if piece.size() > 0:
#                             intersects = true
#                     if intersects:
#                         Database.run( "DELETE FROM house_vxs WHERE house_id = %d " % building[ "id" ])
#                         Database.run( "DELETE FROM houses WHERE id = %d " % building[ "id" ])
# 
#                         # also increase the gap between walls when a tower is removed
#                         var idx := -1; var type = "city";
#                             # connected walls - the ones touching the tower removed
#                         var conn_walls_ids := []; var wall = modules_[ "walls" ].sections[ type ]
# 
#                         while idx == -1:
#                             idx = wall[ "towers" ].find( building[ "id" ])
# 
#                             if idx > -1:
#                                 conn_walls_ids.append( wall[ "segments" ][ idx ])
#                                 conn_walls_ids.append( wall[ "segments" ][ idx - 1 ])
#                                 wall[ "towers" ][ idx ] = -1 * wall[ "towers" ][ idx ]
#                                 break
#                             if type == "castle":
#                                 break
#                             type = "castle"
#                             wall = modules_[ "walls" ].sections[ type ]
# 
#                         # TODO: Insercao das torres quadradas de portao
#                         for wall_id in conn_walls_ids:
#                             # if the mesh was already included, move the vxs
#                             var mesh_inst := GraphUtils.mesh_by_meta( root_scene, "db_id", wall_id )
# 
#                             if mesh_inst != null:
#                                 var arrays := mesh_inst.mesh.surface_get_arrays( 0 )
#                                 var vxs := arrays[ Mesh.ARRAY_VERTEX ] as PackedVector3Array
#                                 #print( "muro deveria ser corrigido, com ", vxs.size(), " vertices")
#                                 #var ys = vxs.map( func( vec ) -> int : return vec.y )
# 
#                             # if the mesh is in the queue to be added, change the data that is already
#                             # in memory
#                             else:
#                                 var houses_ids = buildings.map( func( item : Dictionary ) -> int:
#                                     return item[ "id" ])
#                                 idx = houses_ids.find( wall_id )
#                                 #print( "muro ainda a ser criado precisa de correcao: ", idx )
# 
#                         wall[ "towers" ] = wall[ "towers" ].filter( func( item ) -> bool:
#                             return item > 0 )
#                         return
#         else:
#             # wall segments
#             for pt in building_coords:
#                 building_2d.append( Vector2( pt.x, pt.z ))

    var polis := Geometry2D.offset_polygon( building_2d, -0.75, Geometry2D.JOIN_ROUND )
    if polis.size() > 0:
        building_2d = polis[ 0 ]
    else:
        print( "🛑 Error: offsetting 0.75m result in no polygon in draw_simple_building" )
        return

    var height_ := 0.1

    # se for o castelo, a altura depende da area

    var area : float = building[ "area" ]
    match tier:
        1:
            # poor houses will have only one or one and a half stores
            height_ = (( area - area ** 0.5 * 2.5 ) / 10 + .5 ) if area < 40. else 6

        2:
            # middle class houses will have two stores with some small variation in height
            height_ = 5.0
            if area <= 60:
                height_ = 6
            if area < 50:
                height_ = 6.5
        3:
            # in master houses it is inversely dependent on the area: houses with
            # more ground area usually don't have several stores
            if area >= 130:
                height_ = 5.0
            if area >= 90 and area < 130:
                height_ = 7.5
            if area < 90:
                height_ = 9.0
        4,8:
            # in noble houses it is inversely dependent on the area: houses with more 
            # ground area usually don't have several stores. 8 is public, special building
            if area >= 600:
                height_ = 4.0
            if area >= 300 and area < 600:
                height_ = 7.0
            if area < 300:
                height_ = 10.0
            if tier == 8:
                height_ += 1.
        5:
            height_ = 3.0 + ceili( building[ "area" ] ** ( 1.0 / 3.0 ))
        # 6:
        #     # castle wall towers. Big cities have taller towers.
        #     var increase = clamp( float( Database.burg_info[ "population" ]) / 5000.0, 0.0, 6.0 )
        #                                     # towers are taller than walls
        #     height_ = ( 6.0 + increase ) * ( 1.2 if building_2d.size() >= 35 else 1.0 )
        # 7:
        #     # city wall towers. Big cities have taller walls.
        #     var increase = clamp( float( Database.burg_info[ "population" ]) / 5000.0, 0.0, 6.0 )
        #     height_ = ( 6.0 + increase )  * ( 1.0 if building_2d.size() >= 35 else 0.8 )

    # a random component in all heights
    height_ -= 1.
            # det_randf records the random number 1st used
            # to keep generation deterministic
    height_ += App.det_randf( "height " + str( building[ "id" ]))

    var arrays := GraphUtils.extrude_up( building_2d, height_ )

    var st = SurfaceTool.new()
    st.create_from_arrays( arrays, Mesh.PRIMITIVE_TRIANGLES )
    st.generate_normals()
    var mesh = st.commit()

    var mesh_instance = MeshInstance3D.new()
    mesh_instance.mesh = mesh
    mesh_instance.custom_aabb = mesh.get_aabb()

    var material = StandardMaterial3D.new()

    var building_texture := ""
    match tier: 
        1:
            building_texture = "res://resources/textures/wood_wall/wood_shutter_"
        2:
            building_texture = "res://resources/textures/stone_wall/rustic_stone_wall_"
        3:
            building_texture = "res://resources/textures/rock_wall/rock_wall_13_"
        4,8:
            building_texture = "res://resources/textures/stone_decorated/pavement_03_"

            if tier == 8:
                material.albedo_color = Color.YELLOW
        5:
            building_texture = "res://resources/textures/castle_sandstone/large_sandstone_blocks_"
#         6, 7:
#             building_texture = "res://resources/textures/brick_wall/stacked_brick_wall_"

    if tier >= 1:
        material.albedo_texture = load( building_texture + "diff_1k.png" )
        #material.albedo_color = Color(0.6, 0.6, 0.6)

        material.roughness_texture = load( building_texture + "rough_1k.png" )

        material.normal_enabled = true
        material.normal_texture = load( building_texture +  "nor_gl_1k.png" )

        material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC

        material.uv1_triplanar = true
        material.uv1_scale = Vector3( 0.15, 0.15, 0.15 )

    #material.cull_mode = StandardMaterial3D.CULL_DISABLED
    mesh_instance.set_surface_override_material( 0, material )

    #root_scene.get_viewport().debug_draw = Viewport.DEBUG_DRAW_WIREFRAME
    mesh_instance.set_meta( "category", "building" )
    mesh_instance.set_meta( "db_id", str( building[ "id" ]))
    root_scene.add_child( mesh_instance )


func draw_simple_blocks( highlights : Dictionary = {}) -> void:
    print( "Buildings Manager: drawing simple blocks as 2D" )

    # [{ "id": block_id, "area": ..., "tier": ..., "coordinates": [ Vector3 ]}, ... ]
    var blocks = Database.get_lots() # table_ = 'blocks'

    # note q se for chamada sem a generate_buildings antes, nao teremos destaques
    # para nobres, artesaos, etc
    for block in blocks:
        draw_simple_block( block, highlights )


func draw_simple_block( block: Dictionary, highlights : Dictionary = {}) -> void:
    if !( "coordinates" in block ):
        print( "empty block" )
        return

    # block ~> { "id": block_id, "area": ..., "tier": ..., "coordinates": [ Vector3 ]}
    var block_id = block[ "id" ]
    var block_coords = block[ "coordinates" ]

    var block_2d : PackedVector2Array = []
    for pt in block_coords:
        block_2d.append( Vector2( pt.x, pt.z ))

    var arrays := GraphUtils.extrude_up( block_2d, 0.1 )

    var st = SurfaceTool.new()
    st.create_from_arrays( arrays, Mesh.PRIMITIVE_TRIANGLES )
    st.generate_normals()
    var mesh = st.commit()

    var mesh_instance = MeshInstance3D.new()
    mesh_instance.mesh = mesh
    mesh_instance.custom_aabb = mesh.get_aabb()

    #var material = StandardMaterial3D.new()
    #var area := int( GraphUtils.area_2d( building ))

    #if area < 500:
    #    material.albedo_color = Color( 0.6, 0.55, 0.48 ) # Tom de pedra/argila de construção antiga
    #else:
    #    material.albedo_color = Color.RED

    var material = StandardMaterial3D.new()
    #var wood_texture := "res://resources/textures/wood_wall/wood_shutter_"
    #material.albedo_texture = load( wood_texture + "diff_1k.png" )
    material.albedo_color = Color( 0.5, 0.5, 0.5 )

    if "castle" in highlights:
        if block[ "tier" ] == 5:
            material.albedo_color = Color.RED

    if "nobles" in highlights:
        if block[ "tier" ] == 4:
            material.albedo_color = Color.ORANGE

    if "masters" in highlights:
        if block[ "tier" ] == 3:
            var ctr : Vector3 = mesh.get_aabb().get_center()
            var castle_center_s = Database._get_burg_info( "castle_center" )
            var castle_center := Vector3()
            castle_center = str_to_var( castle_center_s.replace( "(", "Vector3(" ))

            var dist : float = ( castle_center - ctr ).length()
            material.albedo_color = Color( 0, 0, dist / 700.0 )

    if block[ "tier" ] == 2:
        material.albedo_color = Color.PURPLE

    if block[ "tier" ] == 1:
        material.albedo_color = Color.BROWN

    if block[ "tier" ] == 8:
        material.albedo_color = Color.YELLOW

    #material.roughness_texture = load( wood_texture + "rough_1k.png" )

    #material.normal_enabled = true
    #material.normal_texture = load( wood_texture +  "nor_gl_1k.png" )

    #material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC

    #material.uv1_triplanar = true
    #material.uv1_scale = Vector3( 0.6, 0.6, 0.6 )

    #material.cull_mode = StandardMaterial3D.CULL_DISABLED
    mesh_instance.set_surface_override_material( 0, material )

    #material.cull_mode = StandardMaterial3D.CULL_DISABLED
    #mesh_instance.material_override = material

    if !root_scene:
        var tree = Engine.get_main_loop() as SceneTree
        root_scene = tree.current_scene

    #root_scene.get_viewport().debug_draw = Viewport.DEBUG_DRAW_WIREFRAME
    mesh_instance.set_meta( "category", "building" )

    if material.albedo_color != Color( 0.5, 0.5, 0.5 ):
        root_scene.add_child( mesh_instance )


############################################################################################################
## 
## Detalhes no Algoritmo de geracao de casas
## 
## 1 - se a area do quarteirao (o q chamei de building é um quarteirao) for menor do q 200m2, ela nao 
##      pode ser uma casa de alto padrao
## 
## 2 - proporcao da populacao:
##       tier 1: 35% pobres, casas de 1 a 1.5 pavimentos, 35m2 => 4 a 6 pessoas 
##              area ( 35 * 35 = 1225 de 5955 ~> 30% da area da cidade)
##       tier 2: 50% artesaos, 40 a 70m2, 2 a 3 pavimentos => 5 a 8 (pode chegar a 11) 
##              area ( 50 * 55 = 2750 ~> 39% )
##       tier 3: 12% mestres, 80 a 150m2, 3 a 4 pavimentos => 8 a 15 pessoas com empregados residentes e agregados
##              area ( 12 * 115 = 1380 ~> 20% )
##       tier 4: 3% nobreza (+VIPs), 200m2++ ~> 3 a 5+ pavimentos, fortificados => 15 a 40 com coorte
##              area ( 3 * 200 = 600 ~> 11% )
##       tier 5: castelo ou casa nobre principal (nao necessariamente prefeitura ou algo assim, casa dos lideres
##              da cidade, qq tamanho
## 
## 3 - Verifica-se se existe uma muralha, e se existe, somente os pobres vivem fora dela
## 
## 4 - Se ha uma castelo (distrito ou cercado por muralha interna), ele eh detectado. Se nao há, o predio 
##      com a maior area eh escolhido
##
## 5 - Apos a criacao das casas de nobres, q sao as q estao proximas ao castelo e tem 200m+, seguindo a
##      distribuicao de nobres por casa, calcula-se a proporcao dos mestres artesaos e mercadores ricos,
##      e a quantidade de metros quadrados total da cidade para eles
## 
## 6 - selecionam-se quarteiroes maiores q 80m2 dentro da muralha (se E) em torno do castelo que ja nao
##      sao casas de nobres. Se eles forem maiores q 150m2, aplica-se subdivisao.
## 
## 7 - algoritmo de subivisao: escolhe-se uma aresta, cria-se uma copia do quarteirao, desloca-se essa copia para 
##      o ponto central dessa aresta, e subtrai-se a copia do bloco. Isso forma uma das divisoes. A outra é obtida
##      subtraindo-se o bloco assim formado do original.
## 
## 8 - verifica-se se o resultado da divisao resulta em areas aceitaveis (variando entre 40 e 150m2, das faixas
##      de 40 a 70 para classe media e 80 a 150 para mestres artesaos e mercadores ricos.
## 
## 9 - se a divisao falha em um dos lados para MENOR, o bloco q falha (menor q 40m2) se torna um estabulo. 
##      Se falhar nos 2 (o q deve ser impossivel, pq um bloc de 80m2 nunca seria dividido em 2 de menos de 40)
##      o quarteirao é removido e se torna uma area verde interna.

## 10 - se a divisao falha em qq dos lados para MAIOR, cada bloco maior é dividido repetidam/e ate sucesso ou falha.


func _get_dist_sql() -> String:
    return """
        SELECT
                b.id as block_id,
                b.area,
                ABS(  ABS( SUM( x ) / COUNT( * ) - 359.514007568359 )
                        + ABS( SUM( y ) / COUNT( * ) - 0.0 )
                        + ABS( SUM( z ) / COUNT( * ) - 44.7348289489746 )
                ) as castle_dist
          FROM  blocks b
         INNER  JOIN
                block_vxs vxs
            ON  vxs.block_id = b.id
           AND  b.burg_seed = {map_seed_id}
           AND  b.area >= 200
         WHERE
                b.tier != 5  -- exclude castle
            GROUP  BY
                vxs.block_id
            ORDER  BY
                castle_dist
            LIMIT  {limit}
    """


func burg_pre_process() -> void:
    # global noble_houses

    print( "Buildings Manager: analyzing burg data" )

    var population : int = int( Database.burg_info[ "population" ])
    # deterministic, we can calculate every time even with data in the DB
    var nobles : int = int( float( population ) * 0.03 )
    burg_name = Database.burg_info[ "name" ]

    print( "no burgo ", burg_name, " temos ", nobles, " nobres" )
    Database.add_info( "nobles", str( nobles ))
        # min, max # of houses
    var min_nobles_per_house : int = 15
    var max_nobles_per_house : int = 40
    var noble_houses_range := [ 
        int( clamp( ceili( float( nobles ) / float( max_nobles_per_house )), 1, nobles )),
        int( clamp( ceili( float( nobles ) / float( min_nobles_per_house )), 1, nobles ))]

    var noble_houses_qtt := int( noble_houses_range[ 0 ])
    var diff : int = noble_houses_range[ 1 ] - noble_houses_range[ 0 ]
    noble_houses_range[ 1 ] = noble_houses_range[ 0 ] + diff / 2

    if noble_houses_range[ 1 ] > noble_houses_range[ 0 ]:
        # num of houses for nobles in this burg.
        # det_randi_range stores the random number to be deterministic
        noble_houses_range.append( 
            App.det_randi_range( "noble_houses_range", noble_houses_range[ 0 ], noble_houses_range[ 1 ]))
                # noble_houses_range = [ min, max, random_value_in_between ]
        noble_houses_qtt = noble_houses_range[ 2 ]
        print( "no burgo ", burg_name, " temos ", noble_houses_qtt, " casas de nobres" )
        Database.add_info( "noble houses", str( noble_houses_qtt ))

    var nobles_per_house := []

    # check if the info is in the DB already (this fn was already executed in the past)
    var info : String = Database._get_burg_info( "nobles per house" )

    # TODO: REFACT: com a estrategia de salvar os numeros aleatorios, nao precisamos mais
    # rodar novamente se os dados ja estao na base

    # we may have the info in DB already but since we have to call randi_range to put the
    # rand num generator in the correct state, we calculate again
    nobles_per_house.resize( noble_houses_qtt )
    nobles_per_house.fill( min_nobles_per_house )

    diff = nobles - min_nobles_per_house * noble_houses_qtt

    var count = 0;

    while diff > 0 and count < 10000:
        var house_num : int = App.random.randi_range( 0, noble_houses_qtt - 1 )
        if nobles_per_house[ house_num ] < max_nobles_per_house:
            nobles_per_house[ house_num ] += 1
            diff -= 1
        count += 1

    print( "no burgo ", burg_name, ", nobres por casas: ", nobles_per_house )
    # dont add again nor update if the info is already in the DB
    if info == "":
        Database.add_info( "nobles per house", str( nobles_per_house ))

    var _local_burg_info_debug = Database.burg_info
        # castle center must be in the database - in generata_buiding calling get_castle
        # will update it if it is not calculated yet - so it must be called before this fn
        # (an in fact it calls this fn)
    var castle_center_s = Database._get_burg_info( "castle_center" )
    var castle_center := Vector3()
    castle_center = str_to_var( castle_center_s.replace( "(", "Vector3(" ))

    var sql := _get_dist_sql()

    # check if we have the info in the database and avoid calculate again in this case.
        # Here we look for records of city blocks updated to reflect that the entire block is
        # a noble house (tier 4)
    noble_houses = Database.run( """
        SELECT  id as block_id,
                area
          FROM
                blocks
         WHERE
                burg_seed = %d
           AND  tier = 4

        """ % Database.map_seed_id
    )

    var noble_houses_id_list = []
    var noble_id_list_s := ""

    # if there are no blocks marked as noble houses, that means that we didn't determine
    # which blocks would contain noble houses in the past for this burg
    if noble_houses.size() == 0 or noble_houses[ 0 ][ "block_id" ] == null:
        var noble_sql = sql.format({
            "cx": castle_center.x,
            "cy": 0.0,
            "cz": castle_center.z,
            "map_seed_id": Database.map_seed_id,
            "limit": noble_houses_qtt
        });

        # search for blocks with 200m2+, exclude the castle (that must be determined before,
        # so get_castle must be called before this fn), and sort using manhattan distance to
        # the castle. We limit to the number of noble houses that we already know that exists
        # in the burg (and can recover less than this number if there are not enough blocks 
        # with 200m2+)
        noble_houses = Database.run( noble_sql )

        # if there are not enough blocks, remove the area restriction - we will have in this
        # burg nobles with less money, or that culturally use less space
        if noble_houses.size() < noble_houses_qtt:
            noble_sql = noble_sql.replace( "AND  b.area >= 200", "AND  b.area >= 80 " )
            noble_sql = noble_sql.replace( "LIMIT  " + str( noble_houses_qtt ),
                "LIMIT  " + str( noble_houses_qtt - noble_houses.size()))

            var small_nobles := Database.run( noble_sql )
            noble_houses.append_array( small_nobles )

        # TODO: se nao se achar mais casas de nobres, estamos num vilarejo e ai a quantidade de
        # nobres tem q ser reduzida
        if noble_houses.size() < noble_houses_qtt:
            print( "nao eh possivel alocar ", noble_houses_qtt, " casas de nobres" )

        noble_houses_id_list = noble_houses.map( func( house ) -> int : return house[ "block_id" ])
        noble_id_list_s = str( noble_houses_id_list ).replace( "[", "" ).replace( "]", "" )

        # update the DB, marking all the blocks with tier 4 (nobles). Noble houses will always
        # use all the block, even if it is huge.
        Database.run( """
            UPDATE  blocks
               SET  tier = 4
             WHERE  burg_seed = %d
               AND  id in (%s)

            """ % [ Database.map_seed_id, 
                noble_id_list_s
        ])

        # create the houses at the city blocks in the DB
        for noble_id in noble_houses_id_list:
            var house_name := "noble_" + str( noble_id )
                # this fn will not overwrite if the house already is in the DB
            Database.copy_block_as_house( noble_id, 4, house_name ) # tier 4, nobles

    # now start the analisys related to the next tier in the descending order of more importance
    # in the burg. Tier 3 is for masters and rich merchants. Since we will need a 2D subdivision
    # algorithm to cut large city blocks in more than one house, we won't determine all the houses
    # here, instead just sort the lines in the DB that can be used for that

    noble_houses_id_list = noble_houses.map( func( house ) -> int : return house[ "block_id" ])
    noble_id_list_s = str( noble_houses_id_list ).replace( "[", "" ).replace( "]", "" )

    var area_sql := """
        SELECT  SUM( area ) as area_tot
          FROM  blocks
         WHERE  burg_seed = %d

    """ % Database.map_seed_id

    var res = Database.run( area_sql )
    var area_tot := float( res[ 0 ][ "area_tot" ])
    total_area = area_tot

    # for masters and rich merchants we are using a fixed value of 12% of the city total population.
    # That include the masters and merchants and their families and extended associates that live in
    # the same house. Probably a better simulation would be to vary this number a little, randomically,
    # but for now we will use a fixed ratio
    var masters : int = int( float( population ) * 0.12 )
        # same for the area of their houses, fixed in 23% of total city area
    var area_masters := area_tot * .23
    var m_per_p = area_masters / float( masters )

    print( "the burg has ", masters, " masters and families with ", m_per_p, " square meters per person" )

    var master_sql = sql.format({
        "cx": castle_center.x,
        "cy": 0.0,
        "cz": castle_center.z,
        "map_seed_id": Database.map_seed_id,
        "limit": noble_houses_qtt
    });

    # same criteria, proximity with the castle, but the area restriction is now 80m2+
    master_sql = master_sql.replace( "AND  b.area >= 200", "AND  b.area >= 80" )

    # exclude all the blocks reserved for the castle and the nobles.
    # Notice that if we have already runned in the past and the blocks already have
    # a tier 3 tag, they are all being selected anyway
    master_sql = master_sql.replace( "b.tier != 5", "b.tier < 4" )
    # remove the limit - all remaining blocks with appropriare areas will be selected
    master_sql = master_sql.replace( "LIMIT  " + str( noble_houses_qtt ), "" )

    # [{ block_id: ..., area: ..., castle_dist: ... }, ...]
    var master_blocks_raw := Database.run( master_sql )

    for i in range( master_blocks_raw.size()):
        # { block_id: ..., area: ..., castle_dist: ... }
        var house := master_blocks_raw[ i ]

        # check if house is inside the walls, if the city has one
        var allowed := true
        if "city" in modules_[ "walls" ].sections:
            var city_wall = modules_[ "walls" ].sections[ "city" ][ "v2" ]
            var house_vxs = Database.get_block_query( "b.id = %d" % house[ "block_id" ])

            for coord in house_vxs[ "coordinates" ]:
                var test_vx = Vector2( coord.x, coord.z )
                if !Geometry2D.is_point_in_polygon( test_vx, city_wall ):
                    allowed = false
                    break

        if allowed:
            # [{ block_id: ..., area: ..., castle_dist: ... }, ...]
            master_blocks.append( house )

    # master_blocks contain the result, all blocks not used by the castle or nobles inside
    # the city wall if there is one. 

    print( "city pre processing finished" )


func burg_process_2() -> void:
    print( "Buildings Manager: analyzing burg data (2)" )

    # now start the analisys related to the next tier in the descending order of more importance
    # in the burg. Tier 2 is for middle class (popolo minuto). Since we will need a 2D subdivision
    # algorithm to cut large city blocks in more than one house, we won't determine all the houses
    # here, instead just sort the lines in the DB that can be used for that

    # deterministic, we can calculate every time even with data in the DB
        # popolo minuto - middle class. We use a 50% fixed ratio (see comment
        # on burg_pre_process about 12% for masters - search for 12%)
    var population : int = int( Database.burg_info[ "population" ])
    var minuto : int = int( float( population ) * 0.5 )

    burg_name = Database.burg_info[ "name" ]

    print( "no burgo ", burg_name, " temos ", minuto, " pessoas na classe media" )
    Database.add_info( "minuto", str( minuto ))

    var castle_center_s = Database._get_burg_info( "castle_center" )
    var castle_center := Vector3()
    castle_center = str_to_var( castle_center_s.replace( "(", "Vector3(" ))

    var sql := _get_dist_sql()

    var minuto_sql = sql.format({
        "cx": castle_center.x,
        "cy": 0.0,
        "cz": castle_center.z,
        "map_seed_id": Database.map_seed_id,
        "limit": 0
    });

    # criteria is proximity with the castle, but the area restriction is now 40m2+
    minuto_sql = minuto_sql.replace( "AND  b.area >= 200", "AND  b.area >= 40" )

    # exclude all the blocks reserved so far.
    # Notice that if we have already runned in the past and the blocks already have
    # a tier 2 tag, they are all being selected anyway
    minuto_sql = minuto_sql.replace( "b.tier != 5", "b.tier < 3 AND b.tier != 1" )
    # remove the limit - all remaining blocks with appropriare ares will be selected
    minuto_sql = minuto_sql.replace( "LIMIT  0", "" )

    # [{ block_id: ..., area: ..., castle_dist: ... }, ...]
    var minuto_blocks_raw := Database.run( minuto_sql )

    for i in range( minuto_blocks_raw.size()):
        # { block_id: ..., area: ..., castle_dist: ... }
        var house := minuto_blocks_raw[ i ]

        # check if house is inside the walls, if the city has one
        var allowed := true
        if "city" in modules_[ "walls" ].sections:
            var city_wall = modules_[ "walls" ].sections[ "city" ][ "v2" ]
            var house_vxs = Database.get_block_query( "b.id = %d" % house[ "block_id" ])

            for coord in house_vxs[ "coordinates" ]:
                var test_vx = Vector2( coord.x, coord.z )
                if !Geometry2D.is_point_in_polygon( test_vx, city_wall ):
                    allowed = false
                    break

        if allowed:
            # [{ block_id: ..., area: ..., castle_dist: ... }, ...]
            minuto_blocks.append( house )

    # minuto_blocks contain the result, all blocks not used yet, inside
    # the city wall if there is one. 

    print( "city processing (2) finished" )


func burg_process_3() -> void:
    print( "Buildings Manager: analyzing burg data (3)" )

    # now start the analisys related to the last tier in the descending order of more importance
    # in the burg. Tier 1 is for the poor. We will need a 2D subdivision
    # algorithm to cut large city blocks in more than one house, but we determine all the houses
    # here (because just the poor houses are left at this point). We still sort the lines in the DB 
    # that can be used for that, but we don't need to calculate distance from the castle or test
    # if the houses are inside the wall

    # deterministic, we can calculate every time even with data in the DB
        # popolo minuto - middle class. We use a 50% fixed ratio (see comment
        # on burg_pre_process about 12% for masters - search for 12%)
    var population : int = int( Database.burg_info[ "population" ])
    var poor : int = int( float( population ) * 0.35 )

    burg_name = Database.burg_info[ "name" ]

    print( "no burgo ", burg_name, " temos ", poor, " pessoas pobres" )
    Database.add_info( "poor", str( poor ))

    var poor_sql := """
        SELECT  b.id as block_id,
                b.area, b.tier
          FROM  blocks b
         WHERE
                b.tier = 0  -- just the blocks not used so far
           AND  b.burg_seed = %d

    """ % Database.map_seed_id

    # [{ block_id: ..., area: ..., castle_dist: ... }, ...]
    poor_blocks = Database.run( poor_sql )

    # poor_blocks contain the result, all blocks not used yet - the last blocks remaining

    print( "city processing (3) finished" )
