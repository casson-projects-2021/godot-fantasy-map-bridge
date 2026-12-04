class_name GraphUtils


# TODO: uvs? faz sentido manter essa funcao? a dup_vx abaixo tem resultados 
# melhores em termos de uv
static func extrude_up( poly : PackedVector2Array, height_ : float = 1.0, bottom_ : bool = true, top_: bool = true ) -> Array:
    var n_vxs = poly.size()

    if n_vxs < 3:
        return []

    var vxs := PackedVector3Array()
    vxs.resize( n_vxs * 2 )

    # vertices for bottom and top
    for i in range( n_vxs ):
        var pt = poly[ i ]
        vxs[ i ] = Vector3( pt.x, 0.0, pt.y )
        vxs[ i + n_vxs ] = Vector3( pt.x, height_, pt.y )

    # triangulate poly with the right winding order
    var inv_poly = poly.duplicate(); inv_poly.reverse()
    var poly_idx := Geometry2D.triangulate_polygon( inv_poly )

    # indices.size = base.idxs.size + topo.idxs.size + n_vxs (faces) * 6 ( 1 face por vx, 2 tris )
    var bott_ : int = 1 if bottom_ else 0
    var topo_ : int = 1 if top_ else 0
    var n_idx = poly_idx.size() * bott_ + poly_idx.size() * topo_ + n_vxs * 6

    var idxs := PackedInt32Array()
    idxs.resize( n_idx )

    var cursor : int = 0
    var local_quad := [ 3, 0, 1, 1, 2, 3 ]
    var above : int = n_vxs

    for vx_pos in range( n_vxs ):
        var vx_nxt : int = ( vx_pos + 1 ) % n_vxs
        var lookup : Array[ int ] = [ vx_pos, vx_nxt, vx_nxt + above, vx_pos + above ]
        for local_i in local_quad:
            idxs[ cursor ] = lookup[ local_i ]
            cursor += 1

    if bottom_:
        for i in range( poly_idx.size()):
            idxs[ cursor ] = poly_idx[ i ]
            cursor += 1

    if top_:
        poly_idx = Geometry2D.triangulate_polygon( poly )
        for i in range( poly_idx.size()):
            idxs[ cursor ] = poly_idx[ i ] + above
            cursor += 1

    var arrays := []
    arrays.resize( Mesh.ARRAY_MAX )

    arrays[ Mesh.ARRAY_VERTEX ] = vxs
    arrays[ Mesh.ARRAY_INDEX ] = idxs

    return arrays


static func extrude_up_dup_vx( poly : PackedVector2Array, height_ : float = 1.0, bottom_ : bool = true, top_: bool = true ) -> Array:
    var n_vxs = poly.size()
    print( "extrude_up_dup_vx" )
    if n_vxs < 3:
        return []

    var vxs := PackedVector3Array()

    # vxs for each face will be duplicated to avoid problems with normals
        # poly.size * 2 ~> bottom + top + 1 face per vx = 4 * vxs, 1 quad per vx (2 tris)
        # structure of vxs is [ n_vxs vxs of bottom][ n_vxs vxs of top][ 4 vx face1 ]...
    vxs.resize( n_vxs * 2 + 4 * n_vxs )
    var normals = PackedVector3Array()
    normals.resize( vxs.size())

    # vertices for bottom and top
    for i in n_vxs:
        var pt = poly[ i ]
        vxs[ i ] = Vector3( pt.x, 0.0, pt.y )
        vxs[ i + n_vxs ] = Vector3( pt.x, height_, pt.y )

    var p0 = vxs[ 2 ]; var p1 = vxs[ 1 ]; var p2 = vxs[ 0 ]
    var normal_ = ( p1 - p0 ).cross( p2 - p0 ).normalized() * -1

    for i in n_vxs:
        normals[ i ] = normal_

    p0 = vxs[ n_vxs ]; p1 = vxs[ n_vxs + 1 ]; p2 = vxs[ n_vxs + 2 ]
    normal_ = ( p1 - p0 ).cross( p2 - p0 ).normalized() * -1

    for i in n_vxs:
        normals[ i + n_vxs ] = normal_

    # triangulate poly with the right winding order
    var inv_poly = poly.duplicate(); inv_poly.reverse()
    var poly_idx := Geometry2D.triangulate_polygon( inv_poly )

    # indices.size = base.idxs.size + topo.idxs.size + n_vxs (faces) * 6 ( 1 face per vx, 2 tris )
    var bott_ : int = 1 if bottom_ else 0
    var topo_ : int = 1 if top_ else 0
    var n_idx = poly_idx.size() * bott_ + poly_idx.size() * topo_ + n_vxs * 6

    var idxs := PackedInt32Array()
    idxs.resize( n_idx )

    var idx_pos : int = 0
    var local_quad := [ 3, 0, 1, 1, 2, 3 ]
    var above : int = n_vxs

    var pos = n_vxs * 2
    for vx_pos in n_vxs:
        var vx_nxt : int = ( vx_pos + 1 ) % n_vxs
        # copy the vxs
        var lookup : Array[ int ] = [ vx_pos, vx_nxt, vx_nxt + above, vx_pos + above ]
        for vx_ in lookup:
            vxs[ pos ] = vxs[ vx_ ]
            pos += 1

        p0 = vxs[ pos - 4 ]; p1 = vxs[ pos - 3 ]; p2 = vxs[ pos - 2 ]
        normal_ = ( p1 - p0 ).cross( p2 - p0 ).normalized() * -1

        for i in 4:
            normals[ pos - ( 4 - i )] = normal_

        var offset : int = vx_pos * 4 + n_vxs * 2
        lookup = [ offset, offset + 1, offset + 2, offset + 3 ]
        for local_i in local_quad:
            idxs[ idx_pos ] = lookup[ local_i ]
            idx_pos += 1

    if bottom_:
        for i in range( poly_idx.size()):
            idxs[ idx_pos ] = poly_idx[ i ]
            idx_pos += 1

    if top_:
        poly_idx = Geometry2D.triangulate_polygon( poly )
        for i in range( poly_idx.size()):
            idxs[ idx_pos ] = poly_idx[ i ] + above
            idx_pos += 1

    var arrays := []
    arrays.resize( Mesh.ARRAY_MAX )

    arrays[ Mesh.ARRAY_VERTEX ] = vxs
    arrays[ Mesh.ARRAY_INDEX ] = idxs
    arrays[ Mesh.ARRAY_NORMAL ] = normals

    # uvs - use a face 2D projection approach, since we are
    # extruding in y axis
    var uvs : PackedVector2Array = []
    uvs.resize( vxs.size())

        # structure of vxs is [ n_vxs vxs of bottom][ n_vxs vxs of top][ 4 vx face1 ]...
    var faces : int = 2 + ( vxs.size() - 2 * n_vxs ) / 4
    pos = 0; var v2 = Vector2.ZERO;
    var x_acc : float = 0.

    for i in faces:
        # for top and bottom uvs = x,z
        if i < 2:
            for j in n_vxs:
                pos = i * n_vxs + j
                uvs[ pos ] = Vector2( vxs[ pos ].x, vxs[ pos ].z )

        # in the faces uv are the faces themselves projected on a 2d plane, but their local x 
        # will accumulate around the mesh.To avoid seams the x uv scale must be tuned
        else:
            pos = n_vxs * 2 + ( i - 2 ) * 4
            v2 = Vector2( vxs[ pos ].x, vxs[ pos ].z )
            var nxt_v2 = Vector2( vxs[ pos + 1 ].x, vxs[ pos + 1 ].z )
            var edge = nxt_v2 - v2
            var len_ : float = edge.length()

            uvs[ pos ] = Vector2( x_acc, 0.)
            uvs[ pos + 1 ] = Vector2( x_acc + len_, 0.)
            uvs[ pos + 2 ] = Vector2( x_acc + len_, vxs[ pos + 2 ].y )
            uvs[ pos + 3 ] = Vector2( x_acc, vxs[ pos + 3 ].y )
            x_acc += len_

    arrays[ Mesh.ARRAY_TEX_UV ] = uvs

    return arrays


func add_extrudes( parent_ : Node, texture : String, mesh_list : Array, height_ : float ) -> void:
    for elem in mesh_list:
        var st := SurfaceTool.new()

        var arrays := GraphUtils.extrude_up_dup_vx( elem, height_ )

        st.create_from_arrays( arrays, Mesh.PRIMITIVE_TRIANGLES )
        var mesh = st.commit()

        var instance_ = MeshInstance3D.new()
        instance_.mesh = mesh

        var material = GraphUtils.set_textured_material( texture )
        instance_.mesh.surface_set_material( 0, material )
        instance_.transform = xform

        parent_.add_child( instance_ )


static func set_textured_material( texture_base_name : String ) -> StandardMaterial3D:
    var material = StandardMaterial3D.new()

    material.albedo_texture = load( texture_base_name + "diff_1k.png" )
    #material.albedo_color = Color(0.6, 0.6, 0.6)

    material.roughness_texture = load( texture_base_name + "rough_1k.png" )

    material.normal_enabled = true
    material.normal_texture = load( texture_base_name +  "nor_gl_1k.png" )

    material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC

    material.uv1_triplanar = false
    var uv_scale = 0.25
    material.uv1_scale = Vector3( uv_scale, uv_scale, uv_scale )

    return material


static func area_2d( vertices: Array ) -> float:
    var vxs : Array[ Vector2 ] = []
    for vx in vertices:
        vxs.append( Vector2( vx[ 0 ], vx[ 1 ]))

    return area_2d_v2( vxs )


static func area_2d_v2( vertices: Array ) -> float:
    var n = vertices.size()
    if n < 3:
        return 0.0

    var area = 0.0
    for i in range( n ):
        var p1 = vertices[ i ]
        var p2 = vertices[( i + 1 ) % n ] 

        area += ( p1.x * p2.y ) - ( p2.x * p1.y )

    return abs( area ) / 2.0


static func area_packed_v2( vertices: PackedVector2Array ) -> float:
    return area_2d_v2( vertices )


# to smooth linestrings that (for insance the ones that define the roads)
static func chaikin_smooth( points: Array[ Vector3 ], iterations: int = 2 ) -> Array[ Vector3 ]:
    if points.size() < 3:
        return points

    var current_points = points.duplicate()

    for i in range( iterations ):
        var smoothed: Array[ Vector3 ] = []
        smoothed.append( current_points[ 0 ])

        for j in range( current_points.size() - 1 ):
            var p0 = current_points[ j ]
            var p1 = current_points[ j + 1 ]

            # Cria dois pontos intermediários (25% e 75% do segmento)
            var q = p0.lerp( p1, 0.25 )
            var r = p0.lerp( p1, 0.75 )

            smoothed.append( q )
            smoothed.append( r )

        smoothed.append( current_points[ -1 ])
        current_points = smoothed

    return current_points


static func shrink_poly_v2( poly : Array[ Vector2 ], iteractions : int = 1 ) -> Array[ Vector2 ]:
    var qtt := poly.size()
    if qtt < 3:
        return []
    var curr := poly

    for i in range( iteractions ):
        var next : Array[ Vector2 ] = []

        for j in range( curr.size()):
            var p0 = curr[ j ]
            var p1 = curr[( j + 1 ) % qtt ]
            next.append(( p0 + p1 ) / 2.0 )

        curr = next

        var area = area_2d_v2( curr )
        if area < 2.0:
            break

    return curr


static func shrink_poly( poly : Array[ Array ], iteractions : int = 1 ) -> Array[ Vector2 ]:
    var qtt := poly.size()
    if qtt < 3:
        return []
    var curr := poly

    var next : Array[ Vector2 ] = []

    for i in range( curr.size ):
        var p0 = Vector2( curr[ i ][ 0 ], curr[ i ][ 1 ])
        var p1 = Vector2( curr[( i + 1 ) % qtt ][ 0 ], curr[( i + 1 ) % qtt ][ 1 ])
        next.append(( p0 + p1 ) / 2.0 )

    if iteractions == 1:
        return next
    else:
        return shrink_poly_v2( next, iteractions - 1 )


static func shrink_poly_2d_xz_v3( poly : Array[ Vector3 ], iteractions : int = 1 ) -> Array[ Vector2 ]:
    var qtt := poly.size()
    if qtt < 3:
        return []
    var curr := poly

    var next : Array[ Vector2 ] = []

    for i in range( curr.size()):
        var p0 = Vector2( curr[ i ].x, curr[ i ].z )
        var p1 = Vector2( curr[( i + 1 ) % qtt ].x, curr[( i + 1 ) % qtt ].z )
        next.append(( p0 + p1 ) / 2.0 )

    if iteractions == 1:
        return next
    else:
        return shrink_poly_v2( next, iteractions - 1 )


static func shrink_poly_packed_v2( poly : PackedVector2Array, iteractions : int = 1 ) -> PackedVector2Array:
    var qtt := poly.size()
    if qtt < 3:
        return []
    var curr := poly

    for j in range( iteractions ):
        var next : PackedVector2Array = []
        next.resize( poly.size())

        for i in range( curr.size()):
            var p0 = poly[ i ]
            var p1 = poly[( i + 1 ) % qtt ]
            next[ i ] = (( p0 + p1 ) / 2.0 )

        curr = next

        var area = area_packed_v2( curr )
        if area < 2.0:
            break

    return curr


static func aabb_v2( vertices: Array[ Vector2 ]) -> Rect2:
    if vertices.is_empty():
        return Rect2()

    var rect = Rect2( vertices[ 0 ], Vector2.ZERO )

    for vx in vertices:
        rect = rect.expand( vx )

    return rect


static func aabb_2d_xz_v3( vertices: Array[ Vector3 ]) -> Rect2:
    if vertices.is_empty():
        return Rect2()

    var rect = Rect2( Vector2( vertices[ 0 ].x, vertices[ 0 ].z ), Vector2.ZERO )

    for vx in vertices:
        rect = rect.expand( Vector2( vx.x, vx.z ))

    return rect


static func aabb( vertices: Array[ Array ]) -> Rect2:
    if vertices.is_empty():
        return Rect2()

    var rect = Rect2( Vector2( vertices[ 0 ][ 0 ], vertices[ 0 ][ 1 ]), Vector2.ZERO )

    for vx in vertices:
        var vx_v2 = Vector2( vx[ 0 ], vx[ 1 ])
        rect = rect.expand( vx_v2 )

    return rect


static func aabb_2d_packed( vertices: PackedVector2Array ) -> Rect2:
    if vertices.is_empty():
        return Rect2()

    var rect = Rect2( vertices[ 0 ], Vector2.ZERO )

    for vx in vertices:
        rect = rect.expand( vx )

    return rect


static func move_mesh_vx( tgt : ArrayMesh, pos : int, new_vx : Vector3 ) -> void:
    var mdt := MeshDataTool.new()
    var err := mdt.create_from_surface( tgt, 0 )
    if err != OK:
        return

    mdt.set_vertex( pos, new_vx )

    tgt.clear_surfaces()
    mdt.commit_to_surface( tgt )


static func mesh_by_meta( root: Node, key: StringName, value_ = null ) -> Node:
    var candidates := root.find_children( "*", "Node", true, false )
    for node in candidates:
        var mesh_inst := node as Node
        if _matches_meta( mesh_inst, key, value_ ):
            return mesh_inst
        if mesh_inst.mesh != null and _matches_meta( mesh_inst.mesh, key, value_ ):
            return mesh_inst
    return null


static func _matches_meta( obj: Object, key: StringName, value_ : Variant ) -> bool:
    if not obj.has_meta( key ):
        return false
    if value_ == null:
        return true
    return str( obj.get_meta( key )) == str( value_ )
