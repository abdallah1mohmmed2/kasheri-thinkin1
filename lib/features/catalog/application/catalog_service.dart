import '../data/catalog_repository.dart';
import '../domain/catalog_models.dart';
import '../domain/catalog_validation.dart';

abstract interface class CatalogReader {
  @override
  Future<List<CatalogProduct>> searchProducts(
    String query, {
    String? categoryId,
    bool activeOnly = true,
    int limit = 50,
    int offset = 0,
  });

  @override
  Future<CatalogProductDetails?> getProduct(String id);

  @override
  Future<CatalogProductDetails?> findByBarcode(String rawBarcode);

  @override
  Future<List<CatalogUnit>> listUnits(String productId);
}

class CatalogService implements CatalogReader {
  CatalogService({
    required CatalogRepository repository,
    CatalogValidator validator = const CatalogValidator(),
  })  : _repository = repository,
        _validator = validator;

  final CatalogRepository _repository;

  String get branchId => _repository.branchId;
  final CatalogValidator _validator;

  Future<List<CatalogProduct>> searchProducts(
    String query, {
    String? categoryId,
    bool activeOnly = true,
    int limit = 50,
    int offset = 0,
  }) {
    return _repository.listProducts(
      search: query,
      categoryId: categoryId,
      activeOnly: activeOnly,
      limit: limit,
      offset: offset,
    );
  }

  Future<CatalogProductDetails?> getProduct(String id) {
    return _repository.getProduct(id);
  }

  Future<CatalogProductDetails?> findByBarcode(String rawBarcode) async {
    final barcode = _validator.normalizeBarcode(rawBarcode);
    if (barcode == null) return null;
    return _repository.findByBarcode(barcode);
  }

  Future<void> createProduct(
    CatalogProduct product, {
    String? baseBarcode,
  }) async {
    final validProduct = _validator.validateProduct(product);
    final barcode = _validator.normalizeBarcode(baseBarcode);
    await _repository.createProduct(validProduct, baseBarcode: barcode);
  }

  Future<void> updateProduct(CatalogProduct product) {
    return _repository.updateProduct(_validator.validateProduct(product));
  }

  Future<void> setProductActive(String productId, bool active) {
    return _repository.setProductActive(productId, active);
  }

  Future<List<CatalogCategory>> listCategories() {
    return _repository.listCategories();
  }

  Future<void> saveCategory(CatalogCategory category) {
    return _repository.saveCategory(_validator.validateCategory(category));
  }

  Future<void> archiveCategory(String categoryId) {
    return _repository.archiveCategory(categoryId);
  }

  Future<List<CatalogUnit>> listUnits(String productId) {
    return _repository.listUnits(productId);
  }

  Future<void> saveUnit(CatalogUnit unit) {
    return _repository.saveUnit(_validator.validateUnit(unit));
  }

  Future<void> archiveUnit(String unitId) {
    return _repository.archiveUnit(unitId);
  }
}
