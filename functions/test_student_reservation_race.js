/* eslint-disable require-jsdoc, max-len */

const PROJECT_ID = "my123-99994";

const AUTH_URL =
  "http://127.0.0.1:9099";

const FUNCTIONS_URL =
  `http://127.0.0.1:5001/${PROJECT_ID}/us-central1`;

const EMAIL =
  "seat-test@suneha.local";

const PASSWORD =
  "Test@123456";


async function signIn() {
  const response = await fetch(
      `${AUTH_URL}/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=fake-api-key`,
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
        },
        body: JSON.stringify({
          email: EMAIL,
          password: PASSWORD,
          returnSecureToken: true,
        }),
      },
  );

  const body = await response.json();

  if (!response.ok || !body.idToken) {
    throw new Error(
        `Login failed: ${JSON.stringify(body)}`,
    );
  }

  return body.idToken;
}


async function callFunction(
    name,
    data,
    idToken,
) {
  const response = await fetch(
      `${FUNCTIONS_URL}/${name}`,
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Authorization": `Bearer ${idToken}`,
        },
        body: JSON.stringify({
          data,
        }),
      },
  );

  const body = await response.json();

  if (body.error) {
    return {
      ok: false,
      code: body.error.status || "",
      message: body.error.message || "",
      details: body.error.details || null,
    };
  }

  return {
    ok: true,
    data: body.result || body.data || {},
  };
}


async function releaseIfNeeded(
    result,
    idToken,
) {
  if (
    !result.ok ||
    !result.data ||
    !result.data.studentId ||
    !result.data.token
  ) {
    return;
  }

  const release = await callFunction(
      "releaseStudentCreationSlot",
      {
        studentId: result.data.studentId,
        token: result.data.token,
      },
      idToken,
  );

  if (!release.ok) {
    console.log(
        "WARNING: reservation cleanup failed:",
        release,
    );
  }
}


async function main() {
  console.log(
      "Signing in to Auth emulator...",
  );

  const idToken = await signIn();

  console.log(
      "Authenticated.",
  );

  const suffix = Date.now();

  const studentA =
    `race-a-${suffix}`;

  const studentB =
    `race-b-${suffix}`;

  console.log(
      "Sending TWO reservation requests simultaneously...",
  );

  const [resultA, resultB] =
    await Promise.all([
      callFunction(
          "reserveStudentCreationSlot",
          {
            studentId: studentA,
          },
          idToken,
      ),

      callFunction(
          "reserveStudentCreationSlot",
          {
            studentId: studentB,
          },
          idToken,
      ),
    ]);

  console.log(
      "\nRequest A:",
      resultA,
  );

  console.log(
      "\nRequest B:",
      resultB,
  );

  const results = [
    resultA,
    resultB,
  ];

  const successes =
    results.filter(
        (result) => result.ok,
    );

  const failures =
    results.filter(
        (result) => !result.ok,
    );

  try {
    if (
      successes.length !== 1 ||
      failures.length !== 1
    ) {
      throw new Error(
          `RACE TEST FAILED. Expected 1 success + 1 rejection, got ${successes.length} success(es) and ${failures.length} rejection(s).`,
      );
    }

    const rejected =
      failures[0];

    if (
      rejected.code !==
      "RESOURCE_EXHAUSTED"
    ) {
      throw new Error(
          `RACE TEST FAILED. Expected RESOURCE_EXHAUSTED, got ${rejected.code}: ${rejected.message}`,
      );
    }

    console.log(
        "\n================================",
    );

    console.log(
        "RACE TEST PASSED",
    );

    console.log(
        "1 request = SUCCESS",
    );

    console.log(
        "1 request = REJECTED",
    );

    console.log(
        "Student limit was not over-reserved.",
    );

    console.log(
        "================================",
    );
  } finally {
    /*
     * Test sirf reservation concurrency check karta hai.
     * Successful temporary reservation ko cleanup kar do.
     */
    await releaseIfNeeded(
        resultA,
        idToken,
    );

    await releaseIfNeeded(
        resultB,
        idToken,
    );
  }
}


main().catch((error) => {
  console.error(
      "\nRACE TEST ERROR:",
      error,
  );

  process.exitCode = 1;
});
