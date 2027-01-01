# Local scheduling with Gemma

Redscarf uses the 4-bit Gemma 3 1B instruction model through LiteRT-LM 0.16.1 on 64-bit Android. The Android app includes the runtime. Model weights are downloaded separately. No API key or inference server is required.

## Set up

1. In the chat menu, open **Settings → Gemma · Local AI → Get model**.
2. Follow the [model page](https://huggingface.co/litert-community/Gemma3-1B-IT/blob/main/gemma3-1b-it-int4.litertlm) in your browser. Sign in and review the terms if prompted. Download `gemma3-1b-it-int4.litertlm` (584,417,280 bytes).
3. Keep at least 1.2 GB free after downloading for the private model copy and runtime cache. Choose **Import model**, select the file and wait for verification. Import enables local scheduling help. The original download can be removed after import.
4. Tap **Test Gemma** to run a local sample without creating a real reminder. A returned title verifies that the model responded.
5. Type “Every morning at eight remind me to call Mum”. Review the title, time, recurrence and conflicts. Save or cancel. Also try “Kal subah 8 baje walk yaad dilana”.
6. Switch Gemma off to keep the model for later, or remove the model and cache from Settings. Existing schedules remain available. The model is separate from voice storage and is excluded from chat backups.

## Scope and verification

Standard commands, activity logging, agenda lookup and calendar edits keep their existing paths. For some informal requests that the ordinary parser misses, Crew normalizes supported English and Hinglish time phrases and checks the resulting schedule locally. Only the remaining activity phrase goes to a fresh Gemma conversation. The output can supply a short title. It cannot select a series, change times, call tools or save a schedule. Check all drafts for misinterpretations. Multi-time schedules such as every two hours are outside this integration.

Test on a 64-bit phone with typed input in airplane mode. Check the examples above, cancel a draft, then disable Gemma and try “Read tomorrow at 7 pm”. Also check an incorrect file, a cancelled import and a restart. Device memory and CPU performance vary. Android voice input is a separate service and may use the network.
