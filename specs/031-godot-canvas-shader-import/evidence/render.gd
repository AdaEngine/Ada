extends SceneTree

func _initialize():
    Engine.time_scale = 0.0
    var image = Image.create(32,16,false,Image.FORMAT_RGBA8)
    image.fill(Color.GREEN)
    image.fill_rect(Rect2i(0,0,16,16),Color.TRANSPARENT)
    image.fill_rect(Rect2i(4,4,6,6),Color.WHITE)
    var tex = ImageTexture.create_from_image(image)
    for i in range(3):
        var sprite = Sprite2D.new()
        sprite.texture = tex
        sprite.region_enabled = true
        sprite.region_rect = Rect2(0,0,16,16)
        sprite.position = Vector2(392+40*i,128)
        sprite.scale = Vector2(2,2)
        sprite.flip_h = i==1
        sprite.flip_v = i==1
        sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
        var mat = ShaderMaterial.new()
        mat.shader = load("res://tint.gdshader" if i==2 else "res://sprite_outline.gdshader")
        if i==2:
            sprite.modulate = Color(1,0.5,1,0.5)
        else:
            mat.set_shader_parameter("color", Color.RED if i==0 else Color.BLUE)
            mat.set_shader_parameter("width", 2 if i==0 else 1)
            mat.set_shader_parameter("inside", i==1)
            mat.set_shader_parameter("pattern", 2 if i==1 else 0)
        sprite.material = mat
        root.add_child(sprite)
    await RenderingServer.frame_post_draw
    await RenderingServer.frame_post_draw
    root.get_texture().get_image().save_png("res://godot.png")
    quit()
