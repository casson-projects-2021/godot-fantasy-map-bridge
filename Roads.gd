class_name RoadsManager
extends Node

func _ready() -> void:
    pass

var data : Array[ Dictionary ] = []


func draw_simple_roads() -> void:
    print( "Roads Manager: drawing simple roads" )

    var roads : Array[ Dictionary ] = Database.get_roads()
    data = roads

    for road in roads:
        draw_simple_road( road )


func draw_simple_road( road : Dictionary ) -> void:
    var width = road.get( "width", 4.0 ) # Largura padrão se não vier
    var centerline : Array[ Vector3 ] = road.get( "coordinates", [] )

    if centerline.size() < 2:
        return

    centerline = GraphUtils.chaikin_smooth( centerline, 2 )

    var st = SurfaceTool.new()
    st.begin( Mesh.PRIMITIVE_TRIANGLES )

    var n = centerline.size()
    var escala := 0.1

    for i in range( n ):
        var atual = centerline[ i ]

        # Calcula a direção (tangente) para saber para onde a rua aponta
        # note q os calculos estao em 2D
        var dir := Vector2.ZERO
        var dir3 := Vector3.ZERO

        if i < centerline.size() - 1:
            dir3 = ( centerline[ i + 1 ] - atual ).normalized()
        else:
            dir3  = ( atual - centerline[ i - 1 ]).normalized()
        dir = Vector2( dir3.x, dir3.z )

        # Vetor normal (perpendicular no plano XZ)
        var normal = Vector2( -dir.y, dir.x ) * ( width / 2.0 )

        # Ponto esquerdo e direito da rua (mapeando Y para cima no Godot)
            # Levemente acima do chão (0.05) para evitar z-fighting
        var v_esq = Vector3( atual.x + normal.x, atual.y + 0.05, ( atual.z + normal.y ))
        var v_dir = Vector3( atual.x - normal.x, atual.y + 0.05, ( atual.z - normal.y ))

        st.set_uv( Vector2( v_esq.x * escala, v_esq.z * escala ))
        st.add_vertex( v_esq )

        st.set_uv( Vector2( v_dir.x * escala, v_dir.z * escala ))
        st.add_vertex( v_dir )

    for i in range( n - 1 ):
        var l_atual = i * 2
        var r_atual = i * 2 + 1
        var l_proximo = ( i + 1 ) * 2
        var r_proximo = ( i + 1 ) * 2 + 1

        # Triângulo 1 do Quad
        st.add_index( l_atual )
        st.add_index( r_atual )
        st.add_index( l_proximo )

        # Triângulo 2 do Quad
        st.add_index( r_atual )
        st.add_index( r_proximo )
        st.add_index( l_proximo )

    st.generate_normals()
    var mesh: Mesh = st.commit()

    var mesh_instance = MeshInstance3D.new()
    mesh_instance.mesh = mesh

    #var roads_shader = preload( "res://shaders/road.gdshader")

    #var material = ShaderMaterial.new()
    #material.shader = roads_shader

    var material = StandardMaterial3D.new()
    #material.albedo_color = Color( 0.65, 0.42, 0.31 ) # terracota / argila queimada
        #Color(0.76, 0.69, 0.53) # areia envelhacida / terra batida
    #material.albedo_color = Color.RED

    var road_texture := "res://resources/textures/concrete_rock_path/concrete_rock_path_"

    material.albedo_texture = load( road_texture + "diff_1k.png" )
    material.albedo_color = Color( 0.6, 0.6, 0.6 )

    material.roughness_texture = load( road_texture + "rough_1k.png" )

    material.normal_enabled = true
    material.normal_texture = load( road_texture +  "nor_gl_1k.png" )

    material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC

    material.uv1_triplanar = true
    material.uv1_scale = Vector3( 0.3, 0.3, 0.3 )

    #material.cull_mode = StandardMaterial3D.CULL_DISABLED
    mesh_instance.set_surface_override_material( 0, material )

    var tree = Engine.get_main_loop() as SceneTree
    #tree.current_scene.get_viewport().debug_draw = Viewport.DEBUG_DRAW_WIREFRAME
    mesh_instance.set_meta( "category", "road" )
    tree.current_scene.add_child( mesh_instance )
