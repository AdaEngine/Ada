# Building native game overlays

Display a battle result and route a restart button through an entity's UI context.

## Declare a panel

Save the following declarations in `Sources/Battle.ada`. A builder captures the caller's inputs. Calling `content()` places its children inside the native stack.

```ada
struct Panel<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        VStack(spacing: 4) { content() }
    }
}

struct Battle: View {
    let result: String
    let finished: Bool
    var body: some View {
        Panel {
            Text(result)
            if finished {
                Button("Снова") { restart() }
            }
        }
    }
}
```

## Connect an overlay

On a host with the native view provider installed, create a `UIComponent` with overlay behaviour. Choose a script source, path `Sources/Battle.ada`, and identifier `Battle`. The overlay draws after the scene camera. Keep the existing `.ui` kind for visual editor documents.

Attach the gameplay script to the same entity. Map the two inputs to its exported fields and the button to a parameterless UI action. Replace `battle` with your script's registered identifier.

```json
{
  "scriptBindings": {
    "result": { "script": "battle", "field": "result" },
    "finished": { "script": "battle", "field": "finished" }
  },
  "scriptActions": {
    "restart": { "script": "battle", "method": "restart" }
  }
}
```

In Studio's JSON text fields, enter each inner object separately. In a Swift host, install the provider with `runtime.enableAdaScript(sourceRoot: projectURL)` and pass the project directory containing `Sources`. Supply a `UIBindingContext` with those values and a handler for `restart` to exercise a scene without gameplay.

## Pass several builders to a game panel

This second example is a standalone scene fixture. Save it as `Sources/Game.ada` in a separate project. The first trailing block supplies the header. The next block takes the charge as a number. The footer keeps the caller's action bindings, even though the panel chooses where to place the buttons.

```ada
@scriptable(id: "battle.model", version: 1)
class BattleModel {
    @export var health = 100;
    @export var charge = 35;

    @uiAction
    func damage() {
        health = 0;
        charge = 0;
    }

    @uiAction
    func win() { charge = 100; }

    @uiAction
    func restart() {
        health = 100;
        charge = 35;
    }
}

struct BattlePanel<Header: View, Meter: View, Footer: View>: View {
    let value: Float
    @ViewBuilder let header: () -> Header
    @ViewBuilder let meter: (Float) -> Meter
    @ViewBuilder let footer: () -> Footer

    var body: some View {
        VStack(spacing: 8) {
            header()
            meter(value)
            footer()
        }
    }
}

struct Battle: View {
    let health: Float
    let charge: Float
    var body: some View {
        BattlePanel(value: charge) {
            UI("Label.ui").foregroundColor(.white)
            Rectangle(color: .green).frame(width: health * 2, height: 12)
        } meter: { amount in
            Text("Заряд").font(path: "Fonts/Game.ttf", size: 24).foregroundColor(.white)
            Rectangle(color: .orange).frame(width: amount * 2, height: 12)
        } footer: {
            if health > 0 {
                if charge < 100 {
                    HStack(spacing: 16) {
                        Button("Урон") { damage() }.padding(9).background(.white)
                        Button("Зарядить") { win() }.padding(9).background(.white)
                    }
                } else {
                    Text("Победа").foregroundColor(.white)
                    Button("Снова") { restart() }.padding(9).background(.white)
                }
            } else {
                Text("Поражение").foregroundColor(.white)
                Button("Снова") { restart() }.padding(9).background(.white)
            }
        }
    }
}
```

Save this visual editor document as `Assets/Label.ui` and add a TrueType font with Cyrillic glyphs at `Assets/Fonts/Game.ttf`.

```json
{
  "format": "ada.ui",
  "schemaVersion": 1,
  "root": {
    "type": "Text",
    "arguments": { "text": { "value": "Здоровье" } },
    "modifiers": [{ "type": "fontSize", "arguments": { "value": { "value": 24 } } }]
  }
}
```

On one entity attach `battle.model` version 1 and a script overlay for `Battle`. Set the initial fields to `health = 100` and `charge = 35`. Bind each input to its namesake field on `battle.model` and map `damage`, `win` and `restart` to the corresponding methods on that instance. Start Play and use Tab to select a button, then press Enter or Space. The damage button empties both bars. The charge button fills the second bar. Restart restores both fields.

## Check the preview before Play

In the desktop editor open the AdaScript source and choose a root view in Preview. A view with required builder closures needs a parent, so preview its caller. The editor reads the open document buffer and sibling source files. It looks for the matching UI component in the pane's retained scene or, when no scene is retained, in the saved entry scene. Without a scene mapping, use property defaults for a standalone preview. Supply a mapped action for buttons that call gameplay methods.

The Studio Web editing viewport reads the saved component values in the scene snapshot. It loads component schemas without creating a gameplay VM. Buttons cannot dispatch actions to the running game. Switch to Play to test the actual battle. When a reload fails, correct the source named in the diagnostic and retry.

## Reuse a Swift view

Annotate a Swift view with `@AdaScriptView`. A type named `Badge` exports `BadgeAdaScript.descriptor`. Pass it to `NativeViewRegistry(exports:)` and supply that registry to `AdaScriptView(sources:identifier:registry:inputs:)`. Each host must compile the Swift type and register its descriptor. Supported scalar inputs are String, Bool, Float and Double.

A Swift container can expose several builders. The first block is unlabeled. Use the Swift property names for the remaining blocks. The macro records each builder's input types and order. The following Swift view can pass a name and a number to a row declared in AdaScript.

```swift
@AdaScriptView
struct NativeDialog<Header: View, Row: View, Footer: View>: View {
    @ViewBuilder let header: () -> Header
    @ViewBuilder let row: (String, Float) -> Row
    @ViewBuilder let footer: () -> Footer

    var body: some View {
        VStack {
            header()
            row("Health", 10)
            footer()
        }
    }
}
```

```ada
NativeDialog {
    Text("Start")
} row: { name, amount in
    if amount > 0 { Text(name) }
} footer: {
    Text("End")
}
```

## Choose a collection

Use `ForEach(items, id: \.id) { item in Text(item.name) }` for a small collection. Use `List(items, id: \.id) { item in Text(item.name) }` for lazy rows. Each item needs a unique stable key. The host checks keys before creating visible rows. Use a persistent item identifier across reorders.

## Read gameplay data

The interpreted scene host resolves a declared component on the entity that owns the overlay and a resource in its world. Use reflected fields. For example, a `HitPoints` component can export `hp` and a `Round` resource can export `charge`.

```ada
struct ScoreHUD: View {
    @component let health: HitPoints
    @res let round: Round
    var body: some View {
        let shown = max(0, min(health.hp, 100))
        if shown > 0 && round.charge >= 15 {
            Text("HP " + String(shown))
        }
    }
}
```

The host publishes read-only copies after gameplay updates. For Preview, supply sample objects in the scene inputs, such as `{"health":{"hp":42},"round":{"charge":15}}`. Keep gameplay mutations inside exported actions. Use `Button(item.title) { select(id: item.id) }` for a labelled row action. For local interaction, use `@State var selected: Bool = false` and forward `$selected` to an `@Binding` input.

Expressions support scalar arithmetic, comparisons, short-circuit conditions, member access, `count`, `String`, `abs`, `min` and `max`. Run arbitrary gameplay functions in the gameplay script. Rendering uses the last published values and never enters a gameplay VM during layout.

When a host watches source files, notify its UI runtime with `try runtime.reload(url)`. The host checks affected sibling views before replacing the current mounts. Rejected changes leave their original controls active. On successful reload, obtain fresh actions from the new UI. A container may reuse the same row ID with new values. The previous row callback becomes invalid.

For views that read a component or resource, use `AdaScriptPlugin.reload(sources:in:)` on the running world. This replaces the scheduler's read declarations and the UI together. The file watcher alone cannot add, replace or remove ECS access.

## Try a view in desktop Studio

Open the AdaScript source with its scene available. Static shows saved values without executing actions. Choose Interactive to try buttons with a private copy of the scene inputs. The preview accepts bounded assignments and conditions in mapped `@uiAction` methods. Use exported field names and simple expressions such as `hp = max(0, hp - 10);`. Calls into gameplay systems, external services and unsupported operations require Play. The preview does not run the scene startup or update loop.

Choose Desktop, Wide screen, Tablet, Phone or Custom size. Rotation swaps logical width and height. The phone outline guides composition and does not emulate a mobile OS. Fit scales the entire device. Select the percentage for actual size, use the minus and plus controls to zoom, and scroll when the frame exceeds the panel. Tab moves focus and Enter activates a focused button.

Drag the divider or expand the preview across the workbench. Detach it to move the same session to a second monitor. Close the preview window to return it. Refresh rebuilds the source while retaining compatible model values. Reset restores saved inputs. If the rebuild fails, correct the source and refresh again.

## Host limits

This API is experimental. Use struct views in scene components. Legacy `@view` classes and standalone entry views remain disabled. Check each target host with the intended assets and controls. A portable Studio project ZIP contains editable files. A runnable game also needs a compatible player and its WebAssembly runtime.

## Place a group in world space

Save these views in `Sources/UI/Hero.ada`. In native Studio select **UI Component**, **World Space**, the script and `HeroPanels`. Map `choose` to an @uiAction method on the same entity or register a Swift handler on its scriptBindingContext. Bind `lift` to an exported number to move just the card.

```ada
struct HeroCard: View {
    let title: String
    var body: some View {
        VStack {
            Text(title)
            Button("Choose") { choose() }
        }
    }
}

struct HeroPanels: View {
    let lift: Float = 0.4
    var body: some View {
        SpatialView {
            Attachment(id: "hero-card") {
                HeroCard(title: "Knight")
            }
            .frame(width: 0.18, height: 0.26)
            .position(x: 0, y: lift, z: 1)
            .offset(z: 0.1)
            .rotation3DEffect(0.25, axis: .x)
            .billboard(.camera)
        }
    }
}
```

Use unique IDs within a group. Different entities can reuse the same script. Outer frame, position and offset values use metres. Rotation uses radians with .x, .y or .z. A camera billboard replaces the orientation while facing the viewer. Use .billboard(.none) to keep the authored rotation. Inside the attachment, ordinary AdaUI layout uses points. Set .pointsPerMeter(1000) on the attachment to control the conversion. Select an ordinary View as the source for one panel sized by the inspector. Opening an OS immersive space stays in the host.
