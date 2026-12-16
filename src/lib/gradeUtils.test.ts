import { describe, expect, test } from 'bun:test';
import { calculatePositions, getPrimaryProficiencyRemark, isPrimaryReportCardClass } from './gradeUtils';

describe('getPrimaryProficiencyRemark', () => {
  test('uses the primary proficiency bands', () => {
    expect(getPrimaryProficiencyRemark(100)).toBe('Advance');
    expect(getPrimaryProficiencyRemark(80)).toBe('Advance');
    expect(getPrimaryProficiencyRemark(79)).toBe('Proficient');
    expect(getPrimaryProficiencyRemark(75)).toBe('Proficient');
    expect(getPrimaryProficiencyRemark(74)).toBe('Approaching Proficiency');
    expect(getPrimaryProficiencyRemark(70)).toBe('Approaching Proficiency');
    expect(getPrimaryProficiencyRemark(69)).toBe('Developing');
    expect(getPrimaryProficiencyRemark(65)).toBe('Developing');
    expect(getPrimaryProficiencyRemark(64)).toBe('Beginning');
  });

  test('rounds fractional overall scores before applying the bands', () => {
    expect(getPrimaryProficiencyRemark(79.5)).toBe('Advance');
    expect(getPrimaryProficiencyRemark(74.5)).toBe('Proficient');
  });
});

describe('isPrimaryReportCardClass', () => {
  test('identifies Basic 1 through Basic 6 as primary', () => {
    expect(isPrimaryReportCardClass('basic1')).toBe(true);
    expect(isPrimaryReportCardClass('Basic 6')).toBe(true);
  });

  test('identifies Basic 7 through Basic 9 as JHS', () => {
    expect(isPrimaryReportCardClass('basic7')).toBe(false);
    expect(isPrimaryReportCardClass('JHS 3')).toBe(false);
  });
});

describe('calculatePositions', () => {
  test('ranks totals for the supplied subject rather than aggregating subjects', () => {
    const positions = calculatePositions([
      { studentId: 'student-a', total: 82 },
      { studentId: 'student-b', total: 75 },
      { studentId: 'student-c', total: 68 },
    ]);

    expect(positions.get('student-a')).toBe(1);
    expect(positions.get('student-b')).toBe(2);
    expect(positions.get('student-c')).toBe(3);
  });
});
