const { jestConfig } = require('@salesforce/sfdx-lwc-jest/config');

module.exports = {
    ...jestConfig,
    moduleNameMapper: {
        // lightning/modal has no Jest stub of its own.
        '^lightning/modal$': '<rootDir>/jest-mocks/lightning/modal',
        ...jestConfig.moduleNameMapper
    },
    modulePathIgnorePatterns: ['<rootDir>/.localdevserver']
};
