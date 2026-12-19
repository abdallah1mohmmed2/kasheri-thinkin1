# Agent 02 — Catalog read contract for POS and other consumers

**Owner:** Agent 02 (Catalog)  
**Branch:** `agent/02-catalog`  
**Baseline:** SQLite schema v8 + shared v9 scaled-money and v10 module/session foundation  
**Status:** API contract published; integration must consume this interface rather than query catalog tables directly.

## 1. Public API

Import:

```dart
import 'package:supermarket_erp/features/catalog/application/catalog_service.dart';
```

The read-only contract is `CatalogReader`, implemented by `CatalogService`:

```dart
abstract interface class CatalogReader {
  Future<List<CatalogProduct>> searchProducts(
    String query, {
    String? categoryId,
    bool activeOnly = true,
    int limit = 50,
    int offset = 0,
  });

  Future<List<CatalogCategory>> listCategories();
  Future<CatalogProductDetails?> getProduct(String id);
  Future<CatalogProductDetails?> findByBarcode(String rawBarcode);
  Future<List<CatalogUnit>> listUnits(String productId);
}
```

For production composition, construct the catalog through `CatalogModule.buildScreen(database:, session:)` for UI, or inject the shared `CatalogService` instance supplied by the application composition root. Never create a second database lifecycle or fabricate a branch session.

## 2. POS lookup sequence

1. Resolve a scanned code using `findByBarcode(rawBarcode)`.
2. If it returns null, treat the barcode as unknown and request explicit product selection; do not guess.
3. For typed search, call `searchProducts(query, activeOnly: true, limit:, offset:)`.
4. Load details with `getProduct(productId)` when the selected product was obtained from a list.
5. Select a unit from `CatalogProductDetails.units` or `listUnits(productId)`.
6. Revalidate product/unit active state and price/currency at the transaction boundary before committing a sale. Catalog lookup is not a stock reservation and does not guarantee availability.

The service normalizes/validates barcodes before lookup. Invalid or unmatched values return null.

## 3. Data and money semantics

- `CatalogProduct.avgCostScaled`: nullable integer in scale 10,000.
- `CatalogProduct.pricingCurrencyCode`: currency code associated with product pricing.
- `CatalogUnit.retailPriceScaled`, `wholesalePriceScaled`, `purchasePriceScaled`: nullable scaled integers (scale 10,000).
- Unit prices inherit the product's pricing currency. A product currency change is rejected when existing non-zero cost or unit prices would otherwise be reinterpreted.
- A null scaled value means no value is available; consumers must not silently treat it as a valid zero price or cost.
- No monetary calculation may use Dart `double`. Parse/format using the shared scaled-money codec and perform calculations in integers with explicit rounding.
- `CatalogUnit.conversionFactor` is a quantity ratio from the schema, not money. It is represented as a finite positive `double`; quantity conversion must apply the inventory/quantity precision contract and must never be reused for monetary arithmetic.

## 4. Ownership boundaries

- Catalog owns product identity, code, category, unit identity, barcode, conversion ratio, product expiry-tracking flag, and catalog price metadata.
- Inventory (Agent 04) owns stock, batches, expiry dates, FEFO, reservations and stock movement.
- Purchasing (Agent 05) owns purchase invoice line capture and batch/expiry capture.
- Finance (Agent 06) owns accounting, customer balances, receipts/payments and posting.
- POS (Agent 03) owns sale orchestration and must pass the same SQLite transaction to inventory and finance according to their published contracts.
- Catalog lookup alone must not create stock movements, reserve stock, post journals, or change customer balances.

## 5. Required POS integration tests

- Resolve an active product by a valid barcode and select the correct unit.
- Unknown/invalid barcode returns null and cannot create a sale line.
- Inactive product is not returned by default active-only search; selected product is revalidated before posting.
- Exact scaled price/cost and currency are preserved without floating-point money arithmetic.
- Missing price/cost is handled as a validation state, not silently coerced to zero.
- Unit conversion uses the quantity precision contract and tests fractional/whole-unit boundaries.
- Sale rollback leaves catalog rows and prices unchanged.

## 6. Known integration gates

- Agent 01 owns active-session bootstrap and navigation registration; Agent 02 must not bypass it.
- This contract does not authorize POS to call catalog repository internals or access catalog tables directly.
- CI must pass on the final synchronized feature head on both Android and Windows before the branch is eligible for merge.
