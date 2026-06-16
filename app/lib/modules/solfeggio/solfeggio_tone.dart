// Static Solfeggio tone table (module spec §2). App-voice labels are claim-free;
// tradition notes are attributed to the tradition, never stated as effects (§4).
// Do NOT replace these with the popular "healing/DNA/miracle-cure" wording.
class SolfeggioTone {
  const SolfeggioTone(this.hz, this.solfege, this.label, this.note, this.center);
  final int hz;
  final String? solfege; // classical name (original six only)
  final String label;    // single theme word shown on the card (app voice)
  final String note;     // attributed tradition note (info tap)
  final String? center;  // tradition's energy-center label
}

const List<SolfeggioTone> kSolfeggioTones = [
  SolfeggioTone(174, null, 'Foundation',
      'The lowest tone; in the Solfeggio tradition associated with grounding and a sense of security.', null),
  SolfeggioTone(285, null, 'Renewal',
      'In the tradition, associated with restoration and renewal.', null),
  SolfeggioTone(396, 'Ut', 'Release',
      'In the tradition, associated with releasing fear and guilt.', 'Root'),
  SolfeggioTone(417, 'Re', 'Change',
      'In the tradition, associated with change and new beginnings.', 'Sacral'),
  SolfeggioTone(528, 'Mi', 'Transformation',
      'The best-known tone; traditionally nicknamed the "Miracle" or "Love" tone, associated with transformation and harmony.', 'Solar plexus'),
  SolfeggioTone(639, 'Fa', 'Connection',
      'In the tradition, associated with relationships and connection.', 'Heart'),
  SolfeggioTone(741, 'Sol', 'Expression',
      'In the tradition, associated with self-expression and finding solutions.', 'Throat'),
  SolfeggioTone(852, 'La', 'Intuition',
      'In the tradition, associated with intuition and inner clarity.', 'Third eye'),
  SolfeggioTone(963, null, 'Awareness',
      'The highest tone; in the tradition associated with awareness and spiritual connection.', 'Crown'),
];

// In-app history/about text (§3) — honest heritage, not proof of any property.
const String kSolfeggioAbout =
    'The solfège names (Ut, Re, Mi, Fa, Sol, La) come from an 11th-century teaching '
    'method by the monk Guido of Arezzo. The specific Solfeggio frequency numbers used '
    'today are modern: proposed in the 1970s by Joseph Puleo and popularized in the 1999 '
    'book "Healing Codes for the Biological Apocalypse," later extended from six tones to '
    'nine. The solfège names are centuries old; the specific frequencies are a modern set '
    'popularized in the late 20th century. We offer them as tones to explore.';

// Section disclaimer (§4).
const String kSolfeggioDisclaimer =
    'These tones and their traditional names are offered for entertainment and personal '
    'exploration. The names and associations come from the Solfeggio tradition and are NOT '
    'claims that any tone produces a physical, psychological, or medical effect. This is not '
    'medical advice. Keep the volume comfortable; if you have epilepsy or a seizure disorder, '
    'are pregnant, or have a pacemaker or implanted device, consult a professional before use.';
