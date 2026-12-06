# Third-party notices

FORM is licensed under the GNU General Public License v3.0 (see LICENSE).

## Loopr

Parts of FORM's food logging are adapted from Loopr (https://github.com/datPascal/Loopr):
`ios/Packages/FormCore/Sources/FormCore/NutritionLabelParser.swift` and
`ios/Packages/FormCore/Sources/FormCore/FoodLineParser.swift`. The sleep debt, sleep need,
regularity and stage range ideas in `ios/Packages/FormCore/Sources/FormCore/SleepNeed.swift` follow
Loopr's SleepKit, and the usual ranges and overnight check in
`ios/Packages/FormCore/Sources/FormCore/PersonalBaseline.swift` follow Loopr's baseline band and
overnight vitals check. The heart rate zones, cardio fitness and heart rate recovery in
`ios/Packages/FormCore/Sources/FormCore/HeartFitness.swift` follow Loopr's DomainKit and AnalyticsKit.

```
MIT License

Copyright (c) 2026 Loopr contributors

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## OpenNutriTracker

Parts of FORM's food checks are adapted from OpenNutriTracker
(https://github.com/simonoppowa/OpenNutriTracker), GNU General Public License v3.0: the calories
against macros check, the impossible label checks and the barcode check digit in
`ios/Packages/FormCore/Sources/FormCore/FoodChecks.swift`, "Log again today" in
`ios/FORM/Nutrition/MealEditSheet.swift`, the plural-aware matching and soft ranking in
`ios/Packages/FormCore/Sources/FormCore/FoodSearch.swift`, and the food's own portion words in
`MealDatabaseMatch.portion(named:)` in `MealDescription.swift`.

## FoodYou

FoodYou (https://github.com/maksimowiczm/FoodYou), GNU General Public License v3.0: splitting a logged
dish into its ingredients (`RecipeEngine.unpack` in
`ios/Packages/FormCore/Sources/FormCore/RecipeEngine.swift`) follows its UnpackFoodDiaryEntryUseCase.

## fud-ai

Parts of FORM's food logging are adapted from fud-ai (https://github.com/apoorvdarshan/fud-ai):
the barcode leading-zero matching in `FoodChecks.swift`, the label remembered for an unknown barcode in
`ios/FORM/Nutrition/BarcodeLabelMemory.swift`, the portion rules in the meal photo and
meal description prompts, and the single retry on a busy server in `DirectOpenAIClient.swift`, the "Log food" Siri shortcut and control (`LogFoodIntent` in
`ios/FORM/Platform/Shared/SharedIntents.swift`), several photos of one meal in one scan (`DirectScanPrompting.body(jpegsBase64:)`), and typed amounts
with sums in
`ios/Packages/FormCore/Sources/FormCore/AmountExpression.swift`.

```
MIT License

Copyright (c) 2026 Apoorv Darshan

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## night right

FORM's snore detection uses the snoring sound classifier trained for night right
(https://github.com/nickrcole/nightright): `ios/FORM/Resources/SnoreClassifier.mlmodel`, copied
unchanged from `model/SnoringClassifier2.0.mlmodel`. Its use in
`ios/FORM/Sleep/NightSensor.swift` follows night right's `AudioAnalyzer`.

```
MIT License

Copyright (c) 2023 Nicholas Cole

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```
