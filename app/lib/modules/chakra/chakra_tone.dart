import 'package:flutter/material.dart';

// Static chakra->tone table (module spec §2). App-voice labels are claim-free;
// tradition notes are attributed and symbolic/emotional only — never mapped to
// organs, glands, or conditions, and never "balance/unblock/activate" (§4).
// Listed in body order: Root (bottom) -> Crown (top).
class ChakraTone {
  const ChakraTone(this.chakra, this.sanskrit, this.hz, this.color, this.label, this.note);
  final String chakra;
  final String sanskrit;
  final int hz;
  final Color color;  // traditional color — decorative accent only
  final String label; // single theme word (app voice)
  final String note;  // attributed tradition note (info tap)
}

const List<ChakraTone> kChakraTones = [
  ChakraTone('Root', 'Muladhara', 396, Color(0xFFE05656), 'Grounding',
      'In the yogic tradition, the root chakra is associated with stability and a sense of security; located at the base of the spine; traditional color red.'),
  ChakraTone('Sacral', 'Svadhisthana', 417, Color(0xFFE8923E), 'Creativity',
      'Traditionally associated with creativity and emotional flow; located below the navel; color orange.'),
  ChakraTone('Solar Plexus', 'Manipura', 528, Color(0xFFE8C84E), 'Confidence',
      'Traditionally associated with personal power and confidence; located in the upper abdomen; color yellow.'),
  ChakraTone('Heart', 'Anahata', 639, Color(0xFF5FBF6B), 'Compassion',
      'Traditionally associated with love, compassion, and connection; located at the center of the chest; color green.'),
  ChakraTone('Throat', 'Vishuddha', 741, Color(0xFF4D9BE8), 'Expression',
      'Traditionally associated with communication and self-expression; located at the throat; color blue.'),
  ChakraTone('Third Eye', 'Ajna', 852, Color(0xFF5C6BC0), 'Insight',
      'Traditionally associated with intuition and insight; located between the brows; color indigo.'),
  ChakraTone('Crown', 'Sahasrara', 963, Color(0xFF9D7BFF), 'Awareness',
      'Traditionally associated with awareness and spiritual connection; located at the top of the head; color violet/white.'),
];

const String kChakraAbout =
    'The chakra system comes from ancient Indian yogic and tantric traditions — seven '
    'energy centers from the base of the spine to the crown, each with a Sanskrit name, '
    'color, and symbolic theme. Assigning these specific Hz values to the chakras is a '
    'modern convention (here built on the Solfeggio set); it is not part of the ancient '
    'tradition, and other frequency systems exist. We offer the tones to explore — nothing '
    'more is claimed.';

const String kChakraDisclaimer =
    'These tones, chakra names, and associations are offered for entertainment and personal '
    'exploration. They come from traditional practice and are NOT claims that any tone '
    'produces a physical, psychological, or medical effect, or affects any "energy center," '
    'organ, or condition. This is not medical advice. Keep the volume comfortable; if you '
    'have epilepsy or a seizure disorder, are pregnant, or have a pacemaker or implanted '
    'device, consult a professional before use.';
