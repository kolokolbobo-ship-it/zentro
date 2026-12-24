/// How strongly a clip holds the stage: a request is refused while something
/// of a higher rank is still playing.
enum ZettiPriority { background, mood, reaction, physical }

/// Every clip baked into `assets/zetti3d/zetti.glb`.
enum ZettiAnimation {
  idle('idle', loop: true, priority: ZettiPriority.background),
  lookAround('look_around', priority: ZettiPriority.background),
  blink('blink', priority: ZettiPriority.background),
  sleep('sleep', priority: ZettiPriority.background),
  sleepLoop('sleep_loop', loop: true, priority: ZettiPriority.background),
  wakeUp('wake_up', priority: ZettiPriority.reaction),
  happy('happy'),
  excited('excited', loop: true),
  sad('sad'),
  angry('angry'),
  curious('curious'),
  tapReaction('tap_reaction', priority: ZettiPriority.reaction),
  petReaction('pet_reaction', priority: ZettiPriority.reaction),
  dragReaction('drag_reaction', loop: true, priority: ZettiPriority.physical),
  fall('fall', priority: ZettiPriority.physical),
  impact('impact', priority: ZettiPriority.physical),
  getUp('get_up', priority: ZettiPriority.physical),
  edgeReaction('edge_reaction', priority: ZettiPriority.physical),
  edgeReactionLeft('edge_reaction_left', priority: ZettiPriority.physical),
  dance('dance', loop: true),
  wave('wave'),
  celebrate('celebrate'),
  football('football'),
  typing('typing', loop: true),

  /// Welcome Setup: greets and opens his arms towards the sign-in choices.
  welcome('welcome', priority: ZettiPriority.reaction),

  /// Welcome Setup: delighted by the choice, sets off.
  welcomeChoice('welcome_choice', priority: ZettiPriority.reaction);

  const ZettiAnimation(this.clip, {this.loop = false, this.priority = ZettiPriority.mood});

  /// Name of the animation inside the GLB.
  final String clip;
  final bool loop;
  final ZettiPriority priority;

  /// The clip that starts in exactly the pose this one ends in, if any.
  ZettiAnimation? get continuation => switch (this) {
    sleep => sleepLoop,
    fall => getUp,
    _ => null,
  };
}
