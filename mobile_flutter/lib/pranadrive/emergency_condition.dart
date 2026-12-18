enum EmergencyCondition {
  cardiac,
  stroke,
  trauma,
  respiratory,
  bleeding,
  burns,
  pregnancy,
  other,
}

extension EmergencyConditionDetails on EmergencyCondition {
  String get translationKey => switch (this) {
    EmergencyCondition.cardiac => 'conditionCardiac',
    EmergencyCondition.stroke => 'conditionStroke',
    EmergencyCondition.trauma => 'conditionTrauma',
    EmergencyCondition.respiratory => 'conditionRespiratory',
    EmergencyCondition.bleeding => 'conditionBleeding',
    EmergencyCondition.burns => 'conditionBurns',
    EmergencyCondition.pregnancy => 'conditionPregnancy',
    EmergencyCondition.other => 'conditionOther',
  };

  String get specialty => switch (this) {
    EmergencyCondition.cardiac => 'cardiac',
    EmergencyCondition.stroke => 'stroke',
    EmergencyCondition.trauma => 'trauma',
    EmergencyCondition.respiratory => 'respiratory',
    EmergencyCondition.bleeding => 'blood',
    EmergencyCondition.burns => 'burns',
    EmergencyCondition.pregnancy => 'obstetrics',
    EmergencyCondition.other => 'emergency',
  };

  List<String> get requiredCapabilities => switch (this) {
    EmergencyCondition.cardiac => ['cath_lab', 'icu'],
    EmergencyCondition.stroke => ['ct_mri', 'thrombolysis', 'icu'],
    EmergencyCondition.trauma => [
      'trauma_center',
      'operating_theatre',
      'blood_bank',
      'icu',
    ],
    EmergencyCondition.respiratory => ['high_flow_oxygen', 'icu'],
    EmergencyCondition.bleeding => ['blood_bank', 'operating_theatre'],
    EmergencyCondition.burns => ['burn_unit', 'emergency_icu'],
    EmergencyCondition.pregnancy => [
      'maternity',
      'delivery_room',
      'blood_bank',
    ],
    EmergencyCondition.other => ['emergency_department'],
  };

  List<String> get requiredSpecialists => switch (this) {
    EmergencyCondition.cardiac => ['cardiologist'],
    EmergencyCondition.stroke => ['neurologist'],
    EmergencyCondition.trauma => ['trauma surgeon', 'orthopaedic surgeon'],
    EmergencyCondition.respiratory => [],
    EmergencyCondition.bleeding => [],
    EmergencyCondition.burns => [],
    EmergencyCondition.pregnancy => ['obstetrician'],
    EmergencyCondition.other => ['emergency physician'],
  };

  String get requirementsTranslationKey => switch (this) {
    EmergencyCondition.cardiac => 'requirementsCardiac',
    EmergencyCondition.stroke => 'requirementsStroke',
    EmergencyCondition.trauma => 'requirementsTrauma',
    EmergencyCondition.respiratory => 'requirementsRespiratory',
    EmergencyCondition.bleeding => 'requirementsBleeding',
    EmergencyCondition.burns => 'requirementsBurns',
    EmergencyCondition.pregnancy => 'requirementsPregnancy',
    EmergencyCondition.other => 'requirementsOther',
  };
}
