import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

class AdaptiveBannerAdWidget extends StatefulWidget {
  final void Function(double height)? onAdHeightChanged;

  const AdaptiveBannerAdWidget({Key? key, this.onAdHeightChanged}) : super(key: key);

  @override
  State<AdaptiveBannerAdWidget> createState() => _AdaptiveBannerAdWidgetState();
}

class _AdaptiveBannerAdWidgetState extends State<AdaptiveBannerAdWidget> {
  BannerAd? _bannerAd;
  bool _isAdLoaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _loadAdaptiveBanner();
  }

  Future<void> _loadAdaptiveBanner() async {
    if (_bannerAd != null) return; // Prevent reloading

    final AnchoredAdaptiveBannerAdSize? size =
    await AdSize.getCurrentOrientationAnchoredAdaptiveBannerAdSize(
      MediaQuery.of(context).size.width.truncate(),
    );

    if (size == null) {
      print('Unable to get adaptive banner size.');
      return;
    }

    final banner = BannerAd(
      size: size,
      //TBD adUnitId: 'ca-app-pub-3940256099942544/6300978111', // Test Ad Unit ID
      adUnitId: 'ca-app-pub-7275676428111858/9028567925', // My Ad Unit ID
      listener: BannerAdListener(
        onAdLoaded: (ad) {
          setState(() {
            _bannerAd = ad as BannerAd;
            _isAdLoaded = true;
          });

          // 🔔 Notify parent of the banner height
          widget.onAdHeightChanged?.call(size.height.toDouble());
        },
        onAdFailedToLoad: (ad, error) {
          print('Ad failed to load: $error');
          ad.dispose();

          // 🔕 Set height to 0 only if ad failed
          widget.onAdHeightChanged?.call(60);
        },
      ),
      request: const AdRequest(),
    );

    await banner.load();
  }

  @override
  void dispose() {
    _bannerAd?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_isAdLoaded || _bannerAd == null) {
      return const SizedBox.shrink();
    }

    return Container(
      alignment: Alignment.center,
      width: _bannerAd!.size.width.toDouble(),
      height: _bannerAd!.size.height.toDouble(),
      child: AdWidget(ad: _bannerAd!),
    );
  }
}
