// Compile this fixture with the bundled compiler and --module ada_query_slots.
@system(id: "slots.native")
@access(read: [SlotCoefficients], write: [SlotSample])
class NativeScale {
    @query(SlotSample, SlotCoefficients) var rows;

    func update(context) {
        for (var entry in rows) {
            var target = entry.slotSample;
            var coefficient = entry.slotCoefficients;
            target.size += coefficient.shift;
            target.total = target.size * coefficient.factor;
        }
    }
}
