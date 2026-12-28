import 'package:flutter/widgets.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// Every icon in the app, from one family (Phosphor), named by what it means
/// here. Bold is the working weight; filled marks what is selected.
class AppIcons {
  AppIcons._();

  static const home = PhosphorIconsBold.drop;
  static const homeOn = PhosphorIconsFill.drop;
  static const khaata = PhosphorIconsBold.notebook;
  static const khaataOn = PhosphorIconsFill.notebook;
  static const insights = PhosphorIconsBold.chartDonut;
  static const insightsOn = PhosphorIconsFill.chartDonut;
  static const munshi = PhosphorIconsBold.chatTeardropText;
  static const munshiOn = PhosphorIconsFill.chatTeardropText;
  static const tasks = PhosphorIconsBold.checkCircle;
  static const tasksOn = PhosphorIconsFill.checkCircle;

  static const add = PhosphorIconsBold.plus;
  static const send = PhosphorIconsBold.arrowUp;
  static const backspace = PhosphorIconsRegular.backspace;
  static const check = PhosphorIconsBold.check;
  static const done = PhosphorIconsFill.checkCircle;
  static const next = PhosphorIconsBold.caretRight;
  static const close = PhosphorIconsBold.x;
  static const delete = PhosphorIconsBold.trash;
  static const clear = PhosphorIconsBold.broom;
  static const date = PhosphorIconsBold.calendarBlank;
  static const time = PhosphorIconsBold.clock;
  static const bell = PhosphorIconsBold.bell;
  static const unknown = PhosphorIconsBold.question;
  static const inbox = PhosphorIconsBold.tray;
  static const settings = PhosphorIconsBold.slidersHorizontal;
  static const search = PhosphorIconsBold.magnifyingGlass;
  static const sensing = PhosphorIconsBold.broadcast;
  static const rise = PhosphorIconsBold.trendUp;
  static const twice = PhosphorIconsBold.copy;
  static const show = PhosphorIconsBold.eye;
  static const hide = PhosphorIconsBold.eyeSlash;
  static const open = PhosphorIconsBold.arrowUpRight;
  static const slide = PhosphorIconsBold.handSwipeRight;
  static const look = PhosphorIconsBold.palette;
  static const wallet = PhosphorIconsBold.wallet;
  static const shield = PhosphorIconsBold.shieldCheck;
  static const grip = PhosphorIconsBold.dotsSixVertical;
  static const warning = PhosphorIconsFill.warningCircle;
}

/// Categories are told apart by icon and name, never by colour: ten hues cannot
/// be kept distinct for colour-blind readers.
IconData categoryIcon(String category) => switch (category) {
  'Food' => PhosphorIconsFill.bowlFood,
  'Transport' => PhosphorIconsFill.train,
  'Shopping' => PhosphorIconsFill.bagSimple,
  'Bills' => PhosphorIconsFill.receipt,
  'Entertainment' => PhosphorIconsFill.ticket,
  'Health' => PhosphorIconsFill.heartbeat,
  'Education' => PhosphorIconsFill.graduationCap,
  'Work' => PhosphorIconsFill.briefcase,
  'Friends & Family' => PhosphorIconsFill.usersThree,
  _ => PhosphorIconsFill.coins,
};
