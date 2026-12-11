            child: MobileScanner(
              onDetect: (cap) {
                final code = cap.barcodes.isNotEmpty ? cap.barcodes.first.rawValue : null;
                if (code != null) {
                  final match = _products.where((p) => p['barcode'] == code).toList();
                  if (match.isNotEmpty) {
                    _addToCart(match.first);
                    setState(() => _showCamera = false);
                  }
                }
              },
            ),
