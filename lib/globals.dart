import 'package:flutter/material.dart';

/// App-wide values set once at start (moved here from main.dart so screens can use them).
final GlobalKey<ScaffoldMessengerState> scaffoldMessengerKey = GlobalKey<ScaffoldMessengerState>();

/// Banner art shown at the top of the Charts tab (picked at random at start).
String drawerImage = "assets/wheres_my_money_image1.png";

/// True when the phone is on Indian time: SMS import is offered first.
bool isIndia = false;
