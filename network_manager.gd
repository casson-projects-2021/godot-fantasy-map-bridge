class_name NetworkManager
extends Node

var signaler : Signaler = null

var elapsed := 0.0
var manager : MainLoopManager = null

const save_stats := true
var file = null

var modules_ := {}


# TODO: mudar para o jsdelivr quando estiver estavel
#var html_url: String = "https://cdn.jsdelivr.net/gh/seu-usuario/seu-repo@main/dist/index.html"
var bridge_url: String = "https://fablefacet.com/bridge_interface.html"
var bridge_htm : String = "<span>Error, cannot load bridge interface html from the Internet</span>"

var tcp_server : TCPServer = TCPServer.new()
const PORT = 48291


# le arquivos texto como recursos, da Internet
func _on_request_completed( _result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray ) -> void:
    if response_code == 200:
        bridge_htm = body.get_string_from_utf8()


func open( modules_param : Dictionary ) -> void:
    elapsed = 0.0
    modules_ = modules_param
    
    if manager == null:
        var curr_scene = Engine.get_main_loop() as SceneTree
        curr_scene = curr_scene.current_scene

        var http = HTTPRequest.new()
        curr_scene.add_child( http );
        http.request_completed.connect( _on_request_completed )
        http.request( bridge_url )

        manager = curr_scene.get_meta( "manager" ) if curr_scene else null
        signaler = curr_scene.get_meta( "signaler" ) if curr_scene else null

    var err = tcp_server.listen( PORT )
    if err != OK:
        var err_msg = "NetMan, open, tcp connection failure, request state change to no_tcp"
        push_error( err_msg )
        signaler.state_change_requested.emit( "disconnected", null )


func poll( _elapsed_: float ) -> void:
    if tcp_server.is_connection_available():
        var timeout = Time.get_ticks_msec() + 100 
        var stream := tcp_server.take_connection()

        if !stream:
            var err_msg = "NetMan: tcp_server.is_connection_available is T, but no stream E"
            push_error( err_msg )
            return

        while stream.get_available_bytes() == 0 and Time.get_ticks_msec() < timeout:
            OS.delay_msec( 2 )

        var available = stream.get_available_bytes()

        if available == 0:
            timeout = Time.get_ticks_msec() + 400
            while stream.get_available_bytes() == 0 and Time.get_ticks_msec() < timeout:
                OS.delay_msec( 2 )

        available = stream.get_available_bytes()
        if available == 0:
            var err_msg = "NetMan: received 0 bytes from TCP request after 0.5s"
            push_error( err_msg )
            return

        var raw_data := PackedByteArray()
        var result = stream.get_data( available )
        var err = result[ 0 ]
        raw_data = result[ 1 ]

        if err != OK:
            var err_msg = "NetMan: TCP request raised error "
            push_error( err_msg + str( err ))
            return

        var request_text = raw_data.get_string_from_utf8()

        if request_text.is_empty():
            var err_msg = "NetMan: received empty string from TCP request after 0.5s"
            push_error( err_msg )
            stream.disconnect_from_host()
        else:
            if request_text.begins_with( "GET" ):
                if "/ping" in request_text:
                    var response = "HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok"
                    stream.put_data( response.to_utf8_buffer())

                    signaler.state_change_requested.emit( "browser_connected", null )

                if "/interface" in request_text:
                    var response = "HTTP/1.1 200 OK\r\n"
                    response += "Content-Type: text/html; charset=utf-8\r\n"
                    response += "Content-Length: %d\r\n\r\n" % bridge_htm.length()
                    response += bridge_htm

                    stream.put_data( response.to_utf8_buffer())

            if request_text.begins_with( "POST" ):

                var body_timeout = Time.get_ticks_msec() + 400
                while Time.get_ticks_msec() < body_timeout:
                    var extra = stream.get_available_bytes()
                    if extra > 0:
                        raw_data.append_array( stream.get_data( extra )[ 1 ])
                        OS.delay_msec( 5 )

                request_text = raw_data.get_string_from_utf8()

                if "/burg" in request_text:
                    var parts = request_text.split( "\r\n\r\n", true, 1 )
                    var body = parts[ 1 ] if parts.size() > 1 else ""

                    var response = "HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok"
                    stream.put_data( response.to_utf8_buffer())

                    if save_stats:
                        file = FileAccess.open( "user://gaz_burg_data.json", FileAccess.WRITE )
                        file.store_string( body )
                        file.close()

                    var geojson_dict : Dictionary = JSON.parse_string( body )
                    var local_walls = %walls
                    Database.load( geojson_dict, modules_ )
                    signaler.state_change_requested.emit( "burg", JSON.parse_string( body ))

            stream.disconnect_from_host()
    #elapsed += elapsed_
