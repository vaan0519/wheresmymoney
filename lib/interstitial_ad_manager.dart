import 'package:flutter/material.dart';
import 'package:get_storage/get_storage.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

class AdManager {
  static final _storage = GetStorage();
  static RewardedInterstitialAd? _rewardedInterstitialAd;
  static bool _isRewardedInterstitialAdReady = false;

  // Test Ad ID (AdMob test ID for rewarded interstitial ads)
  static const String _testAdUnitId = 'ca-app-pub-3940256099942544/5354046379';

  // My Ad ID
  static const String _myAdUnitId = 'ca-app-pub-7275676428111858/2829683598';

  // Get the back button press count
  static int getBackButtonPressCount() {
    return _storage.read('backButtonPressCount') ?? 0;
  }

  // Increment the back button press count
  static Future<void> incrementBackButtonPressCount() async {
    int currentCount = getBackButtonPressCount();
    await _storage.write('backButtonPressCount', currentCount + 1);
  }

  // Reset the back button press count (optional, you can reset it after showing the ad)
  static Future<void> resetBackButtonPressCount() async {
    await _storage.write('backButtonPressCount', 0);
  }

  // Show the exit ad if it's the third press
  static Future<void> showExitAdIfNeeded(BuildContext context) async {
    int pressCount = getBackButtonPressCount();

    if (pressCount % 3 == 0) {
      resetBackButtonPressCount();
      // Show the popup to ask user if they want to watch the ad
      bool? userResponse = await _showExitPopup(context);

      if (userResponse == true) {
        // User agreed to watch the ad
        await showRewardedInterstitialAd();
      }
    }

    // Increment the back button press count after handling the ad logic
    await incrementBackButtonPressCount();
  }

  // Popup asking the user if they want to watch the ad
  static Future<bool?> _showExitPopup(BuildContext context) async {
    return await showDialog<bool>(
      context: context,
      barrierDismissible: false, // user must tap yes or no
      builder: (context) {
        return AlertDialog(
          title: Text('Help us keep improving!'),
          content: Text('Watch an ad to support the developers?'),
          actions: <Widget>[
            TextButton(
              onPressed: () {
                Navigator.of(context).pop(false); // No, exit normally
              },
              child: Text('No'),
            ),
            TextButton(
              onPressed: () {
                Navigator.of(context).pop(true); // Yes, show ad
              },
              child: Text('Yes'),
            ),
          ],
        );
      },
    );
  }

  // Show the rewarded interstitial ad
  static Future<void> showRewardedInterstitialAd() async {
    // Check if the ad is ready before showing
    if (_isRewardedInterstitialAdReady) {
      _rewardedInterstitialAd?.show(
        onUserEarnedReward: (ad, reward) {
          //print('Thank you for your support! User earned reward: ${reward.amount} ${reward.type}');
        },
      );
    } else {
      // If the ad is not ready, log an error or handle the scenario
      //print('Rewarded interstitial ad is not ready.');
    }
  }

  // Load the rewarded interstitial ad
  static void loadRewardedInterstitialAd() {
    RewardedInterstitialAd.load(
      //TBD adUnitId: _testAdUnitId, // Using the test ad ID for rewarded interstitial ad
      adUnitId: _myAdUnitId,
      request: AdRequest(),
      rewardedInterstitialAdLoadCallback:
      RewardedInterstitialAdLoadCallback(
        onAdLoaded: (RewardedInterstitialAd ad) {
          // Successfully loaded the ad
          _rewardedInterstitialAd = ad;
          _isRewardedInterstitialAdReady = true;

          // Optionally, you can add a listener for when the ad is closed
          _rewardedInterstitialAd?.fullScreenContentCallback =
              FullScreenContentCallback(
                onAdDismissedFullScreenContent: (ad) {
                  //print('Ad dismissed');
                  // Reset the ad state or load a new ad
                  _isRewardedInterstitialAdReady = false;
                  loadRewardedInterstitialAd(); // Preload next ad
                },
                onAdFailedToShowFullScreenContent: (ad, error) {
                  //print('Ad failed to show: $error');
                  _isRewardedInterstitialAdReady = false;
                  loadRewardedInterstitialAd(); // Preload next ad
                },
              );
        },
        onAdFailedToLoad: (LoadAdError error) {
          //print('Rewarded interstitial ad failed to load: $error');
          _isRewardedInterstitialAdReady = false;
        },
      ),
    );
  }

  // Optionally reset the count after the ad is shown (e.g., when app is fully closed or after user has seen the ad)
  static Future<void> resetAdTracking() async {
    await resetBackButtonPressCount();
  }
}

