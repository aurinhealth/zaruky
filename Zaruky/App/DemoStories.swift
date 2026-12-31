import Foundation

/// Sample data sets for marketing slideshows (TikTok). Launch with `-demo -demoStory <id>`:
/// the in-memory store is filled with the purchases of that story (English; US dollars, or euros for `eu-` stories),
/// `-demoScreen detail` opens the story's main product and `-demoScreen scan` shows its receipt.
struct DemoStory {
    struct Item {
        let name: String
        let store: String
        /// How long ago it was bought.
        let months: Int
        let days: Int
        let price: Double
        let warrantyMonths: Int
        /// Index into `folders`, or nil for no folder.
        let folder: Int?
    }

    let id: String
    let folders: [String]
    let items: [Item]
    /// Index into `items` of the product the story is about.
    let hero: Int
    let heroSerial: String
    /// Currency of the prices; "EUR" stories are for EU-targeted slideshows.
    var currency = "USD"

    var heroItem: Item { items[hero] }

    static var current: DemoStory? {
        let args = ProcessInfo.processInfo.arguments
        guard DemoMode.isOn, let i = args.firstIndex(of: "-demoStory"), i + 1 < args.count else { return nil }
        return all.first { $0.id == args[i + 1] }
    }

    private static func item(_ name: String, _ store: String, _ months: Int, _ days: Int = 0,
                             _ price: Double, _ warranty: Int = 24, _ folder: Int? = 0) -> Item {
        Item(name: name, store: store, months: months, days: days, price: price, warrantyMonths: warranty, folder: folder)
    }

    static let all: [DemoStory] = [
        // A couple furnishing their first flat; the fridge dies 11 months later.
        DemoStory(id: "newplace", folders: ["New apartment", "Electronics"], items: [
            item("LG French-door fridge", "Home Depot", 11, 4, 1_899.00),
            item("IKEA sofa", "IKEA", 11, 6, 899.00, 120),
            item("Samsung 65\" TV", "Best Buy", 11, 2, 749.99, 12, 1),
            item("Bosch dishwasher", "Lowe's", 11, 3, 849.00),
            item("Dyson V15 vacuum", "Target", 10, 20, 649.99),
            item("Nespresso Vertuo", "Amazon", 9, 0, 169.00),
        ], hero: 0, heroSerial: "LRMVS3006S-71"),
        // Selling a camera second-hand with the receipt and warranty left.
        DemoStory(id: "resale", folders: ["Camera gear", "Electronics"], items: [
            item("Sony A7 IV camera", "B&H Photo", 15, 0, 2_498.00, 24),
            item("Sony FE 24-70mm f/2.8 GM II", "B&H Photo", 15, 0, 2_298.00, 24),
            item("DJI Mini 4 Pro", "Best Buy", 8, 0, 959.00, 12),
            item("Peak Design backpack", "Amazon", 14, 0, 299.95, 120),
            item("iPad Air M3", "Apple Store", 5, 0, 599.00, 12, 1),
        ], hero: 0, heroSerial: "5172839"),
        // A student whose laptop dies in finals week.
        DemoStory(id: "student", folders: ["Uni", "Dorm"], items: [
            item("Dell XPS 13 laptop", "Best Buy", 14, 0, 1_199.99),
            item("Sony WH-CH720N headphones", "Amazon", 9, 0, 149.99, 12),
            item("Logitech MX Keys", "Amazon", 13, 0, 109.99),
            item("Mini fridge", "Walmart", 15, 0, 179.00, 12, 1),
            item("TI-84 Plus CE calculator", "Staples", 20, 0, 149.99, 12),
        ], hero: 0, heroSerial: "8XK2QH3"),
        // New parents: the stroller wheel breaks.
        DemoStory(id: "baby", folders: ["Baby", "Home"], items: [
            item("UPPAbaby Vista stroller", "Target", 7, 0, 999.99),
            item("Nanit baby monitor", "Best Buy", 6, 0, 299.99, 12),
            item("Graco car seat", "Walmart", 8, 0, 329.99, 12),
            item("Philips baby bottle warmer", "Amazon", 6, 0, 59.99),
            item("Owlet Dream Sock", "Target", 5, 0, 299.00, 12),
            item("Dyson Purifier Cool", "Best Buy", 9, 0, 549.99, 24, 1),
        ], hero: 0, heroSerial: "VISTA2-24-55871"),
        // A gift exchanged in January thanks to the receipt kept on the phone.
        DemoStory(id: "gift", folders: ["Gifts 2026", "Home"], items: [
            item("KitchenAid stand mixer", "Macy's", 0, 22, 449.99, 12),
            item("Kindle Paperwhite", "Amazon", 0, 25, 159.99, 12),
            item("Apple AirPods 4", "Apple Store", 0, 27, 129.00, 12),
            item("Lego Botanical set", "Target", 0, 28, 59.99, 12),
            item("Philips air fryer", "Best Buy", 2, 0, 179.99, 24, 1),
        ], hero: 0, heroSerial: "KSM150PS-8821"),
        // Dad's garage: the drill dies, the receipt is on his phone, not in a shoebox.
        DemoStory(id: "garage", folders: ["Garage", "House"], items: [
            item("DeWalt 20V drill", "Home Depot", 26, 0, 199.00, 36),
            item("Makita circular saw", "Lowe's", 18, 0, 249.00, 36),
            item("Honda lawn mower", "Home Depot", 22, 0, 499.00, 36),
            item("Kärcher pressure washer", "Lowe's", 14, 0, 329.00, 24),
            item("Weber gas grill", "Home Depot", 30, 0, 899.00, 120, 1),
        ], hero: 0, heroSerial: "DCD791-4471920"),
        // EU versions (euros, European shops) for slideshows aimed at EU viewers.
        DemoStory(id: "eu-resale", folders: ["Camera gear", "Electronics"], items: [
            item("Sony A7 IV camera", "MediaMarkt", 15, 0, 2_499.00, 24),
            item("Sony FE 24-70mm f/2.8 GM II", "Amazon", 15, 0, 2_299.00, 24),
            item("DJI Mini 4 Pro", "Saturn", 8, 0, 959.00, 24),
            item("Peak Design backpack", "Amazon", 14, 0, 299.95, 120),
            item("iPad Air M3", "Apple Store", 5, 0, 699.00, 24, 1),
        ], hero: 0, heroSerial: "5172839", currency: "EUR"),
        DemoStory(id: "eu-newplace", folders: ["New apartment", "Electronics"], items: [
            item("LG fridge freezer", "MediaMarkt", 11, 4, 1_299.00),
            item("IKEA sofa", "IKEA", 11, 6, 899.00, 120),
            item("Samsung 65\" TV", "Saturn", 23, 2, 899.00, 24, 1),
            item("Bosch dishwasher", "MediaMarkt", 11, 3, 649.00),
            item("Dyson V15 vacuum", "Amazon", 10, 20, 699.00),
            item("Nespresso Vertuo", "Amazon", 9, 0, 179.00),
        ], hero: 0, heroSerial: "GBB72PZ-71", currency: "EUR"),
        DemoStory(id: "eu-gift", folders: ["Gifts 2026", "Home"], items: [
            item("Apple AirPods 4", "Apple Store", 0, 6, 149.00),
            item("Kindle Paperwhite", "Amazon", 0, 9, 169.99),
            item("KitchenAid stand mixer", "MediaMarkt", 0, 11, 499.00),
            item("Lego Botanical set", "Amazon", 0, 12, 59.99),
            item("Philips air fryer", "Saturn", 2, 0, 149.00, 24, 1),
        ], hero: 0, heroSerial: "H7KQ2M4XLP", currency: "EUR"),
        DemoStory(id: "eu-home", folders: ["Home", "Kitchen"], items: [
            item("Bosch washing machine", "MediaMarkt", 14, 0, 649.00),
            item("Dyson V15 vacuum", "Amazon", 10, 20, 699.00),
            item("Samsung 65\" TV", "Saturn", 20, 0, 899.00, 24),
            item("De'Longhi coffee machine", "MediaMarkt", 8, 0, 449.00, 24, 1),
            item("IKEA sofa", "IKEA", 16, 0, 899.00, 120),
        ], hero: 0, heroSerial: "WGG14409BY-62", currency: "EUR"),
    ]
}
