class_name WallsManager
extends Node

# initialized by Database, from Watabou's GeoJSON
var sections := {}


func _build_simple_tower_mesh( radius : float, height_ : float ) -> Array:
    var building_2d : PackedVector2Array = []

    # cilyinder with 36 vertices at the base
    building_2d.resize( 36 )
    for i in range( -18, 18, 1 ):
        building_2d[( i + 18 )] = Vector2( radius * cos( deg_to_rad(( i + 18 ) * 10.0 )),
                                    radius * sin( deg_to_rad(( i + 18 ) * 10.0 )))

    var st := SurfaceTool.new()

    #var arrays := GraphUtils.extrude_up( building_2d, 1.0 )
    var arrays := GraphUtils.extrude_up_dup_vx( building_2d, 1.0 )

    st.create_from_arrays( arrays, Mesh.PRIMITIVE_TRIANGLES )

    var mesh = st.commit()
    var building_texture = "res://resources/textures/brick_wall/stacked_brick_wall_"

    var material = StandardMaterial3D.new()

    material.albedo_texture = load( building_texture + "diff_1k.png" )
    #material.albedo_color = Color(0.6, 0.6, 0.6)

    material.roughness_texture = load( building_texture + "rough_1k.png" )

    material.normal_enabled = true
    material.normal_texture = load( building_texture +  "nor_gl_1k.png" )

    material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC

    material.uv1_triplanar = false
    var uv_scale = 0.25
    material.uv1_scale = Vector3( uv_scale, uv_scale * height_, uv_scale )
    #material.cull_mode = StandardMaterial3D.CULL_DISABLED

#     var shader := Shader.new()
#     shader.code = """
#         shader_type spatial;
#         render_mode unshaded;
#         
#         void fragment() {
#         ALBEDO = NORMAL; // * 0.5 + 0.5;
#         }
#     """
# 
#     var mat := ShaderMaterial.new()
#     mat.shader = shader
#     #mm.mesh.surface_set_material( 0, mat )

    return [ mesh, material ]


func _build_simple_wall_mesh( width_ : float, height_ : float ) -> Array:
    print( "_build_simple_wall_mesh" )
    var building_2d : PackedVector2Array = []
    building_2d.resize( 4 )

    # walls in sections of 4m
    var dir := Vector2( 0, 4.0 )
    var normal := Vector2( -width_, 0 )
    var h := height_

    # simple rectangle aligned with the axis at the origin
    building_2d = PackedVector2Array([ 
        dir / -2.0 + normal / 2.0, dir / -2.0 - normal / 2, 
        dir / 2.0 - normal / 2.0, dir / 2.0 + normal / 2.0 ])

    var st := SurfaceTool.new()

    var arrays = GraphUtils.extrude_up_dup_vx( building_2d, height_ )

    st.create_from_arrays( arrays, Mesh.PRIMITIVE_TRIANGLES )

    var mesh = st.commit()
    var building_texture = "res://resources/textures/brick_wall/stacked_brick_wall_"

    var material = StandardMaterial3D.new()

    material.albedo_texture = load( building_texture + "diff_1k.png" )
    #material.albedo_color = Color(0.6, 0.6, 0.6)

    material.roughness_texture = load( building_texture + "rough_1k.png" )
    #material.roughness = 1.0
    #material.metallic = 0.0
    #material.metallic_specular = 0.0

    #material.rim_enabled = false
    #material.clearcoat_enabled = false
    #material.anisotropy_enabled = false

    #material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

    material.normal_enabled = true
    material.normal_texture = load( building_texture +  "nor_gl_1k.png" )

    material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC

    material.uv1_triplanar = false
    var uv_scale = 0.25
    material.uv1_scale = Vector3( uv_scale, uv_scale, uv_scale )

    #material.cull_mode = StandardMaterial3D.CULL_DISABLED

    return [ mesh, material ]


func generate( roads : RoadsManager ) -> void:
    print( "walls generate" )
    var tower_radius := float( Database.burg_info.get( "towerRadius", 8.0 ))
    var wall_width := float( Database.burg_info.get( "wallThickness", 8.0 )) / 2.0;

    var city_population : float = float( Database.burg_info.get( "population", 3000 ))
    var height_ : float = 6.0

    for type in sections:
        var coords = sections[ type ][ "coordinates" ]
        var increase = clamp( float( city_population ) / 5000.0, 0.0, 6.0 )

        # towers
            # castle wall towers. Bigger cities have taller towers, and towers are taller than walls
        height_ = ( 6.0 + increase ) * ( 1.2 if type == "castle" else 1.0 )

        var tower_ = _build_simple_tower_mesh( tower_radius, height_ )

        var mm := MultiMesh.new()
        mm.transform_format = MultiMesh.TRANSFORM_3D
        mm.mesh = tower_[ 0 ]
        mm.instance_count = coords.size()

        mm.mesh.surface_set_material( 0, tower_[ 1 ])

        for i in mm.instance_count:
            var basis := Basis.IDENTITY
            basis = basis.scaled( Vector3( 1.0, height_, 1.0 ))

            # TODO: detectar o y do terreno
            var xform := Transform3D( basis, coords[ i ])
            mm.set_instance_transform( i, xform )

            # TODO: se as torres tiverem um mesh mais sofisticado com portas e janelas,
            # elas terao q ser rotacionadas

        var mmi := MultiMeshInstance3D.new()
        mmi.multimesh = mm
        mmi.set_meta( "category", "towers" )
        add_child( mmi )

        # walls
            # castle walls. Bigger cities have taller towers, and towers are taller than walls
        height_ = ( 6.0 + increase ) * ( 1.0 if type == "castle" else 0.8 )

        var wall_ = _build_simple_wall_mesh( wall_width, height_ )

        mm = MultiMesh.new()
        mm.transform_format = MultiMesh.TRANSFORM_3D
        mm.mesh = wall_[ 0 ]

        # the walls are built with 4m sections
        var num_walls = coords.size()
        var total_sections : int = 0
        for i in num_walls:
            var dir = ( coords[( i + 1 ) % num_walls ] - coords[ i ])
            var len_ : float = dir.length()
            total_sections += ceili( len_ / 4.0 )
        print( "total sections: ", total_sections )
        mm.instance_count = total_sections

        mm.mesh.surface_set_material( 0, wall_[ 1 ])

        num_walls = coords.size()
        var cont = 0
        for i in range( num_walls ):
            var dir = ( coords[( i + 1 ) % num_walls ] - coords[ i ])
            var len_ : float = dir.length()
            var sections := ceili( len_ / 4.0 )
            dir = dir.normalized()
            var yaw = atan2( dir.x, dir.z )
            var rotat_basis := Basis.IDENTITY.rotated( Vector3.UP, yaw )

            # from the middle point on the sections are pulled back - this way
            # the wall will end precisely at the end point
            var hsect = sections / 2
            var diff := float( sections) * 4.0 -len_

            for j in sections - 1:
                # TODO: detectar o y do terreno
                var local_offset := Vector3.ZERO
                local_offset.z = 0.7 * tower_radius + 3.8 + 4.0 * j
                if j >= hsect:
                    local_offset.z -= diff

                var final_origin : Vector3 = coords[ i ] + ( rotat_basis * local_offset )

                var xform := Transform3D( rotat_basis, final_origin )
                mm.set_instance_transform( cont, xform )
                cont += 1

        mmi = MultiMeshInstance3D.new()
        mmi.set_meta( "category", "walls" )
        mmi.multimesh = mm
        add_child( mmi )


func to_do_in_walls_generate() -> void:
        # we have cases where generated towers and walls will have to be deleted:
        # sometimes they superimpose or clip through roads
    var city_towers_del := []
    var city_walls_del := []

    var type := "castle"     # added to avoid syntax errors

    # list of towers and wall segments ids is populated in this function
    sections[ type ][ "towers" ] = []
    sections[ type ][ "segments" ] = []

    var coords := []     # added to avoid syntax errors

    var num_vxs := int( coords.size())

        # tier 1 to 5 indicate importance. Tier 6 = castle tower or wall,
        # and tier 7 indicate city castle or wall
    var tier := 6 if type == "castle" else 7

        # uniquely identify geo features based on their vertices
    var geo_id : String = ""

    var res := []     # added to avoid syntax errors
    var tower_radius := 8.0     # added to avoid syntax errors
    var wall_width := 8.0     # added to avoid syntax errors

    # walls are defined as the simple polygon they enclose, so we generate based
    # on their vertices
    for i in range( num_vxs ):
        var vx : Vector2 = coords[ i ] # PackedV2

        # towers are defined by their central vx, walls are simple rectangles
        var house_data := { "coordinates": [ vx ], "tier": tier, "notes": type + " tower " + str( i )}

        # castle towers have priority - if something with the same geo_id already
        # exists (it is possible because they are defined with few vertices and superimposed)
        # delete houses with the same geo_id before creating the buildings
        geo_id = Database.get_geo_id([ vx ])
        if tier == 6:
            res = Database.run( """
                DELETE  FROM
                        houses
                    WHERE burg_seed = %d and geo_id = '%s'
                    RETURNING id

                    """ % [ Database.map_seed_id, geo_id ])

            # TODO: Se nao temos sobreposicao exata por vertice de centro, procura 
            # sobreposicao de poliogonos? Nao sei se ocorre nos dados do watabou
            # update: vi muros cruzando blocks em algumas cidades nos dados do watabou,
            # mas ainda nao torres sobrepostas

            if res.size() > 0 and res[ 0 ][ "id" ] != null and res[ 0 ][ "id" ] > -1:
                # if we deleted from the DB a tower from the city wall, record it because
                # engine data and/or related buildings must be updated
                city_towers_del.append( res[ 0 ][ "id" ])

        var id := Database.add_house( -1, house_data ) # block_id = -1, outside all city blocks

        if id == -1: # already in the DB, get the id (geo_id indicate that)
            house_data = Database.get_house_db_by_geoid( geo_id )
            id = house_data[ "id" ]

        sections[ type ][ "towers" ].append( id )

        # add the wall segment.We assume closed poligons, so just one wall per vx
        var wall_edge = Vector2(    coords[( i + 1 ) % num_vxs ].x - vx.x,
                                    coords[( i + 1 ) % num_vxs ].y - vx.y )
        var len_ = wall_edge.length()
        var dir := wall_edge.normalized()
            # 0.7 = just enough to invade the tower circle a little, and it will
            # also provide wall separation if there is no tower.
        var trim_ = dir * (( 0.7 * tower_radius ) if len_ > tower_radius else 0.0 )
        var normal = Vector2( -dir.y, dir.x ) * wall_width

        house_data = { 
            "coordinates": [ vx + trim_ - normal, coords[( i + 1 ) % num_vxs ] - trim_ - normal,
                        coords[( i + 1 ) % num_vxs ] - trim_ + normal, vx + trim_ + normal
                    ], 
            "tier": tier, "notes": type + " wall " + str( i )
        }

        # castle walls also have priority
        geo_id = Database.get_geo_id( house_data[ "coordinates" ])
        if tier == 6:
            res = Database.run( """
                DELETE  FROM
                        houses
                    WHERE  burg_seed = %d 
                    AND  geo_id = '%s'
                RETURNING id

                """ %  [ Database.map_seed_id, geo_id ])

            if res.size() > 0 and res[ 0 ][ "id" ] != null and res[ 0 ][ "id" ] > -1:
                # if we deleted a segment from the city wall, record it because 
                # engine data and/or related buildings must be updated
                city_walls_del.append( res[ 0 ][ "id" ])

        id = Database.add_house( -1, house_data ) # block_id = -1, outside all city blocks

        if id == -1: # already in the DB, get the id
            house_data = Database.get_house_db_by_geoid( geo_id )
            id = house_data[ "id" ]

        sections[ type ][ "segments" ].append( id )

    var pos := 0     # added to avoid syntax errors

    # after all the towers and walls were inserted, update the city lists
    # removing from the list the ids of deleted buildings
    var towers = sections[ "city" ][ "towers" ]
    for removed in city_towers_del:
        pos = towers.find( removed )
        towers[ pos ] = -1 * abs( towers[ pos  ])
    sections[ "city" ][ "towers" ] = towers.filter( func( item ) -> bool: return item > 0 )

    var segments = sections[ "city" ][ "segments" ]
    for removed in city_walls_del:
        pos = segments.find( removed )
        segments[ pos ] = -1 * abs( segments[ pos ])
    sections[ "city" ][ "segments" ] = segments.filter( func( item ) -> bool: return item > 0 )


var uv_step := 0.02


func _unhandled_input( event: InputEvent ) -> void:
    if event is InputEventKey and event.pressed and not event.echo:
        if event.keycode == KEY_KP_ADD or event.keycode == KEY_EQUAL:
            # find the multimesh
            var mmi = GraphUtils.mesh_by_meta( self, "category", "towers" ) as MultiMeshInstance3D

            var mat = mmi.multimesh.mesh.surface_get_material( 0 )
            mat.uv1_scale = Vector3( mat.uv1_scale.x, mat.uv1_scale.y + uv_step, mat.uv1_scale.z )
            mmi.multimesh.mesh.surface_set_material( 0, mat )

            print( "uv1_scale: ", mat.uv1_scale )

        elif event.keycode == KEY_KP_SUBTRACT or event.keycode == KEY_MINUS:
            # find the multimesh
            var mmi = GraphUtils.mesh_by_meta( self, "category", "towers" )

            var mat = mmi.multimesh.mesh.surface_get_material( 0 )
            var next_val := maxf( uv_step, mat.uv1_scale.y - uv_step )
            mat.uv1_scale = Vector3( mat.uv1_scale.x, next_val, mat.uv1_scale.z )
            mmi.multimesh.mesh.surface_set_material( 0, mat )

            print( "uv1_scale: ", mat.uv1_scale )
