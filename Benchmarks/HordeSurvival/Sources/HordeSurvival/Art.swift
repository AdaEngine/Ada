import AdaEngine

/// Original pixel art. Each family shares one texture across the whole arena.
struct Art {
    let mite = pixels([
        "  #       #  ",
        " #p#     #p# ",
        " #r#######r# ",
        "  #rvvvvvr#  ",
        "##rvhvvvvrv##",
        " rvv#####vvr ",
        " #v#wwwww#v# ",
        "##r#yy#yy#r##",
        " vrr#####rrv ",
        " #rprrrrrpr# ",
        " #p##rrr##p# ",
        " #  #p#p#  # ",
        "     # #     "
    ])
    let herald = pixels([
        " #     y     # ",
        " #o#  #w#  #o# ",
        " #yo##oyo##oy# ",
        " #owyoyyyoywo# ",
        "  #oryyyyyro#  ",
        " #orrrrrrrrro# ",
        "#or##ooooo##ro#",
        "#yr#y#####y#ry#",
        " #r#ywyyywy#r# ",
        "#o#roowwwoor#o#",
        "#y##rrryrrr##y#",
        " # #p#rrr#p# # ",
        "   # #opo# #   ",
        "     #y#y#     ",
        "      # #      "
    ])
    let keeper = pixels([
        "        w        ",
        "       wyw       ",
        "    y   w   y    ",
        "      #####      ",
        "    ##wwwww##    ",
        "   #wwwwwwwww#   ",
        "   #wwccccccw#   ",
        "  #wc#######cw#  ",
        "  #wc#cc#cc#cw#  ",
        "   #ct#####tc#   ",
        "  #yycwwwwwcyy#  ",
        " #wwtyyyyyyytww# ",
        " #wtttcwwwctttw# ",
        "#ctttttcyctttttc#",
        "#ttcccctttcccctt#",
        "###  #ctttc#  ###",
        "      #####      "
    ])
    let medkit = pixels([
        "    #####    ",
        "  ##ggggg##  ",
        " #gglllllgg# ",
        " #glbwwwblg# ",
        "#glbbwwwbblg#",
        "#glwwwwwwwlg#",
        "#glwwwwwwwlg#",
        "#glwwwwwwwlg#",
        "#glbbwwwbblg#",
        " #glbwwwblg# ",
        " #gglllllgg# ",
        "  ##ggggg##  ",
        "    #####    "
    ])
    let shot = pixels(["  c  ", " cwc ", "cwwwc", " cwc ", "  c  "])
    let ember = pixels(["  ooo  ", " owywo ", "ow# #wo", "oy   yo", "ow# #wo", " owywo ", "  ooo  "])
    let stain = pixels(["    x   x  ", " x xxxx    ", "   xxxxxx  ", " xxxxxxxx x", "  xxxxxxx  ", "x   xxx  x "])
    let marker = pixels(["   x   ", "  x x  ", " x   x ", "x     x", " x   x ", "  x x  ", "   x   "])
    let ground = makeGround()

    private static func pixels(_ rows: [String]) -> AssetHandle<Texture2D> {
        let colors: [Character: Int] = [
            "g": 0x66ff87, "l": 0x15c962, "b": 0x056441,
            "#": 0x100e21, "p": 0x57255e, "r": 0xa03974, "v": 0xea6388, "h": 0xffc7ba,
            "o": 0xff622b, "y": 0xffdb63, "w": 0xfffee5, "c": 0x55fff3, "t": 0x147895, "x": 0xffffff
        ]
        let width = rows.map(\.count).max() ?? 1
        var image = Image(width: width, height: rows.count)
        for (y, row) in rows.enumerated() {
            for (x, key) in row.enumerated() {
                if let rgb = colors[key] {
                    image.setPixel(in: Point(x: Float(x), y: Float(y)), color: .fromHex(rgb))
                }
            }
        }
        return AssetHandle(Texture2D(image: image, samplerDescription: .init(minFilter: .nearest, magFilter: .nearest)))
    }

    private static func makeGround() -> AssetHandle<Texture2D> {
        var image = Image(width: 256, height: 256, color: .fromHex(0x101a2b))
        for y in 0..<256 {
            for x in 0..<256 {
                let dx = x - 128
                let dy = y - 128
                let radius = dx * dx + dy * dy
                var color = 0x101a2b
                let hash = (x * 1789 ^ y * 1999 ^ (x * y * 31)) % 101
                if hash < 6 { color = 0x142035 }
                if x % 64 == 0 || y % 64 == 0 { color = 0x18263a }
                if (8100...8260).contains(radius) || (9200...9370).contains(radius) { color = 0x1e3041 }
                if abs(dx) + abs(dy) == 72 { color = 0x233349 }
                if min(abs(dx), abs(dy)) <= 1 && (86...100).contains(max(abs(dx), abs(dy))) { color = 0x366071 }
                if hash == 99 && x % 5 == 0 { color = 0x304355 }
                image.setPixel(in: Point(x: Float(x), y: Float(y)), color: .fromHex(color))
            }
        }
        return AssetHandle(Texture2D(image: image, samplerDescription: .init(minFilter: .nearest, magFilter: .nearest)))
    }
}

/// Five-bit scanlines for a small, fixed-width arcade typeface.
struct ReadoutFont {
    let slices: [Character: AssetHandle<Texture2D>]

    init() {
        let glyphs: [Character: [Int]] = [
            "0": [14,17,19,21,25,17,14], "1": [4,12,4,4,4,4,14], "2": [14,17,1,2,4,8,31],
            "3": [30,1,1,14,1,1,30], "4": [2,6,10,18,31,2,2], "5": [31,16,16,30,1,1,30],
            "6": [14,16,16,30,17,17,14], "7": [31,1,2,4,8,8,8], "8": [14,17,17,14,17,17,14],
            "9": [14,17,17,15,1,1,14], "A": [14,17,17,31,17,17,17], "B": [30,17,17,30,17,17,30],
            "C": [15,16,16,16,16,16,15], "D": [30,17,17,17,17,17,30], "E": [31,16,16,30,16,16,31],
            "F": [31,16,16,30,16,16,16], "G": [15,16,16,23,17,17,15], "H": [17,17,17,31,17,17,17],
            "I": [14,4,4,4,4,4,14], "J": [7,2,2,2,2,18,12], "K": [17,18,20,24,20,18,17],
            "L": [16,16,16,16,16,16,31], "M": [17,27,21,21,17,17,17], "N": [17,25,25,21,19,19,17],
            "O": [14,17,17,17,17,17,14], "P": [30,17,17,30,16,16,16], "Q": [14,17,17,17,21,18,13],
            "R": [30,17,17,30,20,18,17], "S": [15,16,16,14,1,1,30], "T": [31,4,4,4,4,4,4],
            "U": [17,17,17,17,17,17,14], "V": [17,17,17,17,17,10,4], "W": [17,17,17,21,21,21,10],
            "X": [17,17,10,4,10,17,17], "Y": [17,17,10,4,4,4,4], "Z": [31,1,2,4,8,16,31],
            ":": [0,4,4,0,4,4,0], ".": [0,0,0,0,0,4,4], "/": [1,1,2,4,8,16,16]
        ]
        let keys = glyphs.keys.sorted()
        var image = Image(width: keys.count * 7, height: 9)
        image.samplerDescription = .init(minFilter: .nearest, magFilter: .nearest)
        for (index, key) in keys.enumerated() {
            for (y, row) in (glyphs[key] ?? []).enumerated() {
                for x in 0..<5 where (row & (16 >> x)) != 0 {
                    let point = Point(x: Float(index * 7 + x + 1), y: Float(y + 1))
                    image.setPixel(in: point, color: .white)
                }
            }
        }
        let atlas = TextureAtlas(from: image, size: SizeInt(width: 7, height: 9))
        slices = Dictionary(uniqueKeysWithValues: keys.enumerated().map { ($1, AssetHandle<Texture2D>(atlas[$0, 0])) })
    }
}
