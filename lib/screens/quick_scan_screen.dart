                child: MobileScanner(
                  onDetect: (capture) {
                    final code = capture.barcodes.isNotEmpty ? capture.barcodes.first.rawValue : null;
                    if (code != null && code.isNotEmpty) {
                      setState(() {
                        _cameraActive = false;
                        _searchCtrl.text = code;
                      });
                      _searchProducts(code);
                    }
                  },
                ),
