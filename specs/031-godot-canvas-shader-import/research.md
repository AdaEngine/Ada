# Renderer decisions
SpriteGraphPipeline shares the vertex stage between stock and custom draws. Reuse its two WESL templates and group 1 binding 24. Inject a final fragment evaluation to avoid multiplying tint twice. Bake both variants for web. Sprite Outline CC0 archive SHA-256 for the extracted shader is 58ba7ad947ca63a94bcb694ed66b8c7f29442b8ffb65ef5c222124b6fcc2cc53.
