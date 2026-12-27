import Foundation

public enum TemplateOrder {
    public static func moveItems(_ template: Template, from source: IndexSet, to destination: Int) -> Template {
        var template = template
        template.items = renumbered(moved(template.items, from: source, to: destination))
        return template
    }

    public static func removeItems(_ template: Template, at offsets: IndexSet) -> Template {
        var template = template
        template.items = renumbered(template.items.enumerated().filter { !offsets.contains($0.offset) }.map(\.element))
        return template
    }

    public static func appendItem(_ template: Template, exercise: Exercise, last: LastSets?) -> Template {
        var template = template
        template.items.append(TemplateItem(
            exerciseID: exercise.id,
            position: template.items.count + 1,
            sets: TemplateFill.sets(for: exercise, last: last),
            restSec: 0,
            supersetGroup: 0,
            notes: ""
        ))
        return template
    }

    public static func nextPosition(_ templates: [Template]) -> Int {
        (templates.map(\.position).max() ?? 0) + 1
    }

    static func moved<Element>(_ elements: [Element], from source: IndexSet, to destination: Int) -> [Element] {
        var rest = elements.enumerated().filter { !source.contains($0.offset) }.map(\.element)
        rest.insert(contentsOf: source.map { elements[$0] }, at: destination - source.count(in: 0 ..< destination))
        return rest
    }

    private static func renumbered(_ items: [TemplateItem]) -> [TemplateItem] {
        items.enumerated().map { index, item in
            var item = item
            item.position = index + 1
            return item
        }
    }
}
