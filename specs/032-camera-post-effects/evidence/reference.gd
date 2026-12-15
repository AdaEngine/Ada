extends SceneTree

func _initialize():
    var viewport = SubViewport.new()
    viewport.size = Vector2i(67,35)
    viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
    root.add_child(viewport)
    var bytes = FileAccess.get_file_as_bytes("res://source.rgba")
    var image = Image.create_from_data(67,35,false,Image.FORMAT_RGBA8,bytes)
    var sprite = Sprite2D.new()
    sprite.centered = false
    sprite.texture = ImageTexture.create_from_image(image)
    sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
    viewport.add_child(sprite)
    var effect = ColorRect.new()
    effect.size = Vector2(67,35)
    var mat = ShaderMaterial.new()
    mat.shader = load("res://pixelate.gdshader")
    effect.material = mat
    viewport.add_child(effect)
    for block in [1,3,4,32]:
        for steps in [0,1,4,16]:
            for dither in [0,1]:
                mat.set_shader_parameter("pixel_size",block)
                mat.set_shader_parameter("palette_steps",steps)
                mat.set_shader_parameter("dither",dither == 1)
                await RenderingServer.frame_post_draw
                await RenderingServer.frame_post_draw
                viewport.get_texture().get_image().save_png("res://pixel-%d-%d-%d.png" % [block, steps, dither])
    quit()
